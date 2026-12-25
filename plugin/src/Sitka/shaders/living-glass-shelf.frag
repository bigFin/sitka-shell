#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 effectSize;
    vec2 viewSize;
    vec4 bounds;      // barBottom, drawerLeft, drawerRight, drawerBottom (logical px)
    vec4 barTint;     // RGB + opacity
    vec4 drawerTint;  // RGB + opacity
    vec4 optics;      // lipWidth, refractionPx, edgeLight, depthRampPx (logical px)
    vec4 glassParams; // frost (0..1), cornerRadius (logical px), dpr (>=1), inkLimitStrength (0..1)
    vec4 rimAndLift;  // rim RGB + light-body ink lift strength (0..1)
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

// Square-law luma soft-knee compression preserves local jade/slate hue while
// guaranteeing text contrast on bright wallpaper regions.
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
    float dy = p.y - bounds.x;
    bool onBar = dy < 0.0;
    bool open = bounds.w > bounds.x && bounds.z > bounds.y;
    bool inDrawerSpan = p.x >= bounds.y && p.x < bounds.z;
    if (!onBar && (!open || !inDrawerSpan || p.y >= bounds.w)) {
        fragColor = vec4(0.0);
        return;
    }

    float lipW = max(optics.x, 0.001);
    vec2 displacement = vec2(0.0);
    float rim = 0.0;
    float inkZone = 1.0;
    float coverage = 1.0;

    if (onBar) {
        // The bar/drawer contact join is not an outside edge: zero bend and
        // zero rim across the join, tapering smoothly into the exposed bar lip.
        float shoulderDistance = max(bounds.y - p.x, p.x - bounds.z);
        float exposed = open ? smoothstep(0.0, lipW, shoulderDistance) : 1.0;
        vec2 edge = lip(-dy) * exposed;
        displacement.y = edge.x;
        rim = edge.y * 0.72;
        inkZone = mix(1.0, smoothstep(optics.x, optics.x + 4.0, -dy), exposed);
    } else {
        float drawerWidth = bounds.z - bounds.y;
        float drawerHeight = bounds.w - bounds.x;
        float r = min(max(glassParams.y, 0.0),
                      min(drawerWidth * 0.5, max(0.0, drawerHeight - 2.0 * optics.x)));
        float leftDist = p.x - bounds.y;
        float rightDist = bounds.z - p.x;
        float bottomDist = bounds.w - p.y;
        bool isRight = p.x >= 0.5 * (bounds.y + bounds.z);
        float sideSign = isRight ? 1.0 : -1.0;
        float sideDist = isRight ? rightDist : leftDist;

        // Signed distance to the drawer perimeter with rounded bottom corners.
        vec2 cornerDelta = vec2(r) - vec2(sideDist, bottomDist);
        float sdf = length(max(cornerDelta, 0.0)) + min(max(cornerDelta.x, cornerDelta.y), 0.0) - r;
        bool inCornerBox = r > 0.0 && cornerDelta.x > 0.0 && cornerDelta.y > 0.0;
        if (inCornerBox) {
            float aa = 0.5 / max(1.0, glassParams.z);
            coverage = 1.0 - smoothstep(-aa, aa, sdf);
            if (coverage <= 0.0) {
                fragColor = vec4(0.0);
                return;
            }
        }

        // Keep side optics out of the bar contact band, then ease them in.
        float shoulder = smoothstep(optics.x, max(2.0 * optics.x, optics.x + 0.001), dy);
        float edgeDist = max(-sdf, 0.0);

        if (inCornerBox) {
            vec2 normal = normalize(vec2(sideSign * cornerDelta.x, cornerDelta.y));
            vec2 cornerLip = lip(edgeDist);
            float dirWeight = mix(isRight ? 0.48 : 1.0, 0.65, normal.y * normal.y);
            displacement = normal * cornerLip.x * shoulder;
            rim = cornerLip.y * dirWeight * shoulder;
        } else {
            vec2 left = lip(leftDist) * shoulder;
            vec2 right = lip(rightDist) * shoulder;
            vec2 bottom = lip(bottomDist);
            displacement = vec2(right.x - left.x, bottom.x);
            rim = max(max(left.y, right.y * 0.48), bottom.y * 0.65);
        }

        float sideInk = mix(1.0, smoothstep(optics.x, optics.x + 4.0, sideDist), shoulder);
        float edgeInk = smoothstep(optics.x, optics.x + 4.0, edgeDist);
        inkZone = mix(sideInk * smoothstep(optics.x, optics.x + 4.0, bottomDist), edgeInk, shoulder);
    }

    float depth = smoothstep(0.0, max(optics.w, 0.001), dy);
    vec4 tint = mix(barTint, drawerTint, depth);
    float frost = clamp(glassParams.x, 0.0, 1.0);
    float blurRadius = mix(mix(0.8, 5.0, frost), mix(1.4, 9.6, frost), depth);
    vec4 backdrop = softWallpaper(p, blurRadius);

    // Distort only the exposed lip with a sharper sample to make refraction legible.
    float bend = clamp(length(displacement), 0.0, 1.0);
    if (optics.y > 0.0 && bend > 0.0) {
        vec2 offset = displacement / max(1.0, length(displacement)) * optics.y;
        backdrop = mix(backdrop, softWallpaper(p + offset, 1.05), bend * 0.88);
    }

    // Back any remaining transparency with the local theme tint, not the
    // unknown scene behind the shelf. Opaque wallpaper samples are unchanged.
    vec3 backed = backdrop.rgb + tint.rgb * (1.0 - clamp(backdrop.a, 0.0, 1.0));
    vec3 body = mix(backed, tint.rgb, tint.a);
    float inkWeight = inkZone * clamp(glassParams.w, 0.0, 1.0);
    body = rimAndLift.w > 0.0 ? vellumBody(body, inkZone * rimAndLift.w) : inkBody(body, depth, inkWeight);
    vec3 glass = mix(body, rimAndLift.rgb, rim * optics.z);
    fragColor = vec4(glass, 1.0) * (coverage * qt_Opacity);
}
