#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 effectSize;
    vec2 viewSize;
    vec2 surfaceOrigin;
    vec2 edgeShape;   // dock: -1 bottom, 0 floating, 1 top, 2 right; chamfer or top shoulder width
    vec4 barTint;     // RGB + opacity at the top shelf contact
    vec4 drawerTint;  // RGB + opacity in the body
    vec4 optics;      // lipWidth, refractionPx, edgeLight, depthRampPx (logical px)
    vec4 glassParams; // frost, cornerRadius, dpr, inkLimitStrength
    vec4 rimAndLift;  // rim RGB + light-body ink lift strength
    float hasUnderlay;
};
layout(binding = 1) uniform sampler2D wallpaper;
layout(binding = 2) uniform sampler2D underlay;

vec4 sampleWallpaper(vec2 p)
{
    vec2 vs = max(viewSize, vec2(1.0));
    vec2 uv = clamp(p, vec2(0.5), vs - 0.5) / vs;
    vec4 top = texture(wallpaper, uv);
    // Qt uploads premultiplied textures, including WallpaperFeed's RGBA image.
    // Composite each tap before frost/refraction so alpha edges filter correctly.
    if (hasUnderlay > 0.0 && top.a < 1.0)
        top += texture(underlay, uv) * (1.0 - top.a);
    return top;
}

vec4 softWallpaper(vec2 p, float radius)
{
    vec2 d = vec2(radius, 0.0);
    return sampleWallpaper(p) * 0.24
        + (sampleWallpaper(p + d.xy) + sampleWallpaper(p - d.xy)
        + sampleWallpaper(p + d.yx) + sampleWallpaper(p - d.yx)) * 0.14
        + (sampleWallpaper(p + d.xx) + sampleWallpaper(p - d.xx)
        + sampleWallpaper(p + vec2(d.x, -d.x))
        + sampleWallpaper(p + vec2(-d.x, d.x))) * 0.05;
}

// x is the lens falloff; y is the narrower directional highlight profile.
vec2 lip(float d)
{
    if (optics.x <= 0.0)
        return vec2(0.0);
    float band = 1.0 - smoothstep(0.0, optics.x, d);
    return vec2(band * band, band * (1.0 - smoothstep(0.45, 2.2, d)));
}

vec3 inkBody(vec3 body, float depth, float weight)
{
    if (weight <= 0.0)
        return body;
    float energy = dot(body * body, vec3(0.2126, 0.7152, 0.0722));
    float knee = mix(0.062, 0.066, depth);
    if (energy <= knee)
        return body;
    float headroom = mix(0.087, 0.086, depth) - knee;
    float excess = energy - knee;
    float compressed = knee + headroom * excess / (headroom + excess);
    return body * mix(1.0, sqrt(compressed / energy), weight);
}

vec3 vellumBody(vec3 body, float weight)
{
    // Soft-knee limit on distance from white, for dark ink over dark wallpaper.
    vec3 shade = 1.0 - body;
    float energy = dot(shade * shade, vec3(0.2126, 0.7152, 0.0722));
    float excess = energy - 0.045;
    if (excess <= 0.0 || weight <= 0.0)
        return body;
    float compressed = 0.045 + 0.023 * excess / (0.023 + excess);
    return 1.0 - shade * mix(1.0, sqrt(compressed / energy), weight);
}

void main()
{
    vec2 p = qt_TexCoord0 * effectSize;
    bool topDock = edgeShape.x > 0.5 && edgeShape.x < 1.5;
    bool bottomDock = edgeShape.x < -0.5;
    bool rightDock = edgeShape.x > 1.5;
    float top = p.y;
    float bottom = effectSize.y - p.y;
    float inset = topDock ? min(top, edgeShape.y) : 0.0;
    float left = p.x - inset;
    float right = effectSize.x - p.x - inset;
    bool rightHalf = rightDock ? false : p.x >= effectSize.x * 0.5;
    float side = rightHalf ? right : left;
    bool upper = !topDock && (bottomDock || top <= bottom);
    float end = upper ? top : bottom;
    vec2 signs = vec2(rightHalf ? 1.0 : -1.0, upper ? -1.0 : 1.0);
    float sideRim = rightHalf ? 0.48 : 1.0;
    float endRim = upper ? 0.72 : 0.65;

    float aa = 0.5 / max(1.0, glassParams.z);
    float lipW = max(optics.x, 0.001);
    // Docked contacts are not outside edges. Fade perpendicular optics in away
    // from them while leaving the actual silhouette in place.
    float sideExposure = topDock ? smoothstep(lipW, 2.0 * lipW, top) : 1.0;
    float endExposure = rightDock ? smoothstep(lipW, 2.0 * lipW, right) : 1.0;
    float coverage = topDock && edgeShape.y > 0.0 ? smoothstep(-aa, aa, side) : 1.0;
    vec2 sideLip = lip(max(side, 0.0)) * sideExposure;
    vec2 endLip = lip(end) * endExposure;
    vec2 displacement = signs * vec2(sideLip.x, endLip.x);
    float rim = max(sideLip.y * sideRim, endLip.y * endRim);
    float inkZone = mix(1.0, smoothstep(optics.x, optics.x + 4.0, side), sideExposure)
        * mix(1.0, smoothstep(optics.x, optics.x + 4.0, end), endExposure);

    vec2 cornerDelta = vec2(glassParams.y) - vec2(side, end);
    bool rounded = glassParams.y > 0.0 && cornerDelta.x > 0.0 && cornerDelta.y > 0.0;
    float chamfer = !topDock && !rightDock && upper && rightHalf ? max(0.0, edgeShape.y) : 0.0;
    if (chamfer > 0.0) {
        // The chamfer replaces the top-right arc. Close to its segment use
        // the diagonal normal, rather than bending toward the missing corner.
        float d = (top + right - chamfer) * 0.70710678;
        coverage *= smoothstep(-aa, aa, d);
        if (d <= min(side, end)) {
            vec2 edge = lip(max(d, 0.0));
            displacement = signs * (edge.x * 0.70710678);
            rim = edge.y * 0.60;
            inkZone = smoothstep(optics.x, optics.x + 4.0, d);
        }
    } else if (rounded) {
        float d = glassParams.y - length(cornerDelta);
        coverage *= smoothstep(-aa, aa, d);
        vec2 normal = normalize(cornerDelta) * signs;
        vec2 edge = lip(max(d, 0.0));
        float exposed = mix(sideExposure, endExposure, normal.y * normal.y);
        displacement = normal * edge.x * exposed;
        rim = edge.y * mix(sideRim, endRim, normal.y * normal.y) * exposed;
        inkZone = mix(1.0, smoothstep(optics.x, optics.x + 4.0, d), exposed);
    }
    if (coverage <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    float depth = topDock ? smoothstep(0.0, max(optics.w, 0.001), top) : 1.0;
    vec4 tint = mix(barTint, drawerTint, depth);
    float frost = clamp(glassParams.x, 0.0, 1.0);
    float blurRadius = mix(mix(0.8, 5.0, frost), mix(1.4, 9.6, frost), depth);
    vec2 outputPixel = surfaceOrigin + p;
    vec4 backdrop = softWallpaper(outputPixel, blurRadius);
    float bend = clamp(length(displacement), 0.0, 1.0);
    if (optics.y > 0.0 && bend > 0.0) {
        vec2 offset = displacement / max(1.0, length(displacement)) * optics.y;
        backdrop = mix(backdrop, softWallpaper(outputPixel + offset, 1.05), bend * 0.88);
    }

    vec3 backed = backdrop.rgb + tint.rgb * (1.0 - clamp(backdrop.a, 0.0, 1.0));
    vec3 body = mix(backed, tint.rgb, tint.a);
    float inkWeight = inkZone * clamp(glassParams.w, 0.0, 1.0);
    body = rimAndLift.w > 0.0 ? vellumBody(body, inkZone * rimAndLift.w) : inkBody(body, depth, inkWeight);
    vec3 glass = mix(body, rimAndLift.rgb, rim * optics.z);
    fragColor = vec4(glass, 1.0) * (coverage * qt_Opacity);
}
