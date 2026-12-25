#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 phosphor;
    vec4 well;
    vec4 optics;   // Glow, anode mesh, ghost lattice, activity
    vec4 geometry; // Logical width/height, DPR, logical corner radius
} ubuf;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 size = ubuf.geometry.xy;
    vec2 p = uv * 2.0 - 1.0;
    float dpr = ubuf.geometry.z;
    vec2 px = uv * size * dpr;

    // A shallow cavity with a darker edge and stronger shadows across the lips.
    float vignette = 1.0 - 0.22 * pow(max(abs(p.x), abs(p.y)), 2.0);
    float lipDistance = min(uv.y, 1.0 - uv.y) * size.y;
    float bevel = mix(0.43, 1.0, smoothstep(0.0, min(4.0, size.y * 0.25), lipDistance));
    vec3 glass = ubuf.well.rgb * vignette * bevel;

    // Keep wires about one physical pixel wide, including at fractional DPR.
    vec2 pitch = max(vec2(3.0), floor(vec2(4.0, 3.0) * dpr + 0.5));
    vec2 wire = abs(mod(px, pitch) - 0.5 * pitch);
    vec2 thin = 1.0 - smoothstep(vec2(0.12), vec2(0.88), wire);
    float mesh = thin.x * thin.y + 0.13 * max(thin.x, thin.y);

    vec2 cell = abs(mod(px, pitch * vec2(3.0, 2.0)) - pitch * vec2(1.5, 1.0));
    float trace = (1.0 - smoothstep(0.12, 0.90, cell.y)) * (1.0 - smoothstep(pitch.x * 0.6, pitch.x, cell.x));
    float bloom = exp(-dot(p * vec2(0.95, 1.85), p * vec2(0.95, 1.85)));
    float emission = (0.047 * ubuf.optics.y * mesh + 0.064 * ubuf.optics.z * trace
        + 0.108 * ubuf.optics.x * ubuf.optics.w * bloom) * bevel;
    glass += ubuf.phosphor.rgb * emission;

    float radius = clamp(ubuf.geometry.w, 0.0, min(size.x, size.y) * 0.5);
    vec2 q = abs(p * size * 0.5) - (size * 0.5 - radius);
    float sdf = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
    float coverage = 1.0 - smoothstep(-0.5 / dpr, 0.5 / dpr, sdf);
    fragColor = vec4(glass, 1.0) * (ubuf.qt_Opacity * coverage);
}
