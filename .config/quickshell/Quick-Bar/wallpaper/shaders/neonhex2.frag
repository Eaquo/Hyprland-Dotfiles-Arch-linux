#version 440

// NEON HONEYCOMB V2 — relief, bevels, lighting and perspective.
// Qt / Quickshell ShaderEffect. Uniform interface kept compatible.
// (shader de Florian, 2026-12-18)

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    float intensity;
    float time;
    vec2  resolution;
    vec4  accent;
};

layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265359;
const float SQRT3 = 1.73205080757;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdHex(vec2 p, float r) {
    p = abs(p);
    return max(dot(p, vec2(0.8660254, 0.5)), p.y) - r;
}

// Staggered hexagonal lattice. Returns nearest cell coordinates and ID.
float hexDistance(vec2 p, float radius, out vec2 local, out vec2 cellID) {
    vec2 spacing = vec2(1.5 * radius, SQRT3 * radius);
    vec2 guess = floor(p / spacing);
    float best = 1e5;
    local = vec2(0.0);
    cellID = vec2(0.0);

    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 id = guess + vec2(float(x), float(y));
            vec2 center = vec2(
                id.x * spacing.x,
                id.y * spacing.y + mod(id.x, 2.0) * spacing.y * 0.5
            );
            vec2 q = p - center;
            float d = sdHex(q, radius);
            if (d < best) {
                best = d;
                local = q;
                cellID = id;
            }
        }
    }
    return best;
}

// Height profile: raised hexagonal tile, rounded bevel and recessed seam.
float tileHeight(vec2 p, float radius, out float edgeDistance,
                 out vec2 cellID, out vec2 local) {
    edgeDistance = hexDistance(p, radius, local, cellID);
    float seed = hash21(cellID);
    float pulse = 0.5 + 0.5 * sin(time * 0.85 + seed * 12.0);
    float height = 0.105 + 0.055 * seed + 0.018 * pulse;

    // Rounded bevel close to the perimeter; deep channel between tiles.
    float bevel = smoothstep(-0.075, -0.005, edgeDistance);
    return height * bevel;
}

vec3 palette(float x) {
    vec3 purple = vec3(0.30, 0.025, 1.0);
    vec3 pink   = vec3(1.00, 0.012, 0.43);
    return mix(purple, pink, smoothstep(-2.2, 2.2, x));
}

vec3 shadeHoneycomb(vec2 p, vec3 viewDir, bool floorSurface) {
    float radius = floorSurface ? 0.58 : 0.49;
    p *= floorSurface ? 0.90 : 1.0;

    // Slow lateral drift creates motion without making the pattern swim.
    p.x += time * (floorSurface ? 0.045 : 0.012);
    float edge;
    vec2 id, local;
    float h = tileHeight(p, radius, edge, id, local);

    // Reconstruct a normal from the height field for actual lighting response.
    float eps = 0.012;
    float e1; vec2 i1, l1;
    float e2; vec2 i2, l2;
    float e3; vec2 i3, l3;
    float e4; vec2 i4, l4;
    float hx1 = tileHeight(p + vec2(eps, 0.0), radius, e1, i1, l1);
    float hx2 = tileHeight(p - vec2(eps, 0.0), radius, e2, i2, l2);
    float hy1 = tileHeight(p + vec2(0.0, eps), radius, e3, i3, l3);
    float hy2 = tileHeight(p - vec2(0.0, eps), radius, e4, i4, l4);

    vec3 normal = normalize(vec3(-(hx1 - hx2) / (2.0 * eps),
                                 -(hy1 - hy2) / (2.0 * eps), 1.0));
    vec3 lightDir = normalize(vec3(-0.48, 0.72, 0.62));
    vec3 halfDir = normalize(lightDir + normalize(viewDir));
    float diffuse = max(dot(normal, lightDir), 0.0);
    float specular = pow(max(dot(normal, halfDir), 0.0), 42.0);

    float seed = hash21(id);
    float pulse = 0.5 + 0.5 * sin(time * 1.1 + seed * 18.0);
    vec3 neon = palette(p.x * 0.22 + seed * 0.45);
    vec3 metal = mix(vec3(0.009, 0.008, 0.022),
                     vec3(0.035, 0.018, 0.075), seed * 0.8);

    // Dark top faces, directional reflections, bright beveled perimeter.
    vec3 col = metal * (0.32 + diffuse * 0.85);
    col += neon * (0.07 + diffuse * 0.10);
    col += vec3(0.45, 0.27, 1.0) * specular * 0.42;

    float rim = exp(-abs(edge + 0.035) * 38.0);
    float innerRim = exp(-abs(edge + 0.105) * 22.0);
    float seam = 1.0 - smoothstep(-0.018, 0.008, edge);
    col += neon * rim * (0.65 + pulse * 1.15);
    col += neon * innerRim * 0.18;
    col *= 1.0 - seam * 0.72;

    // Small bright corner glints move around the hexagonal bevels.
    float corner = pow(max(0.0, sin(atan(local.y, local.x) * 3.0
                                      + time * 0.7 + seed * 6.0)), 18.0);
    col += vec3(0.70, 0.42, 1.0) * corner * rim * 0.85;

    if (floorSurface) {
        col *= 0.78;
        col += neon * rim * 0.35;
    }
    return col;
}

float energyRibbon(vec2 p, float t, float phase) {
    float wave = 0.20 * sin(p.x * 1.05 + t * 0.55 + phase)
               + 0.065 * sin(p.x * 2.6 - t * 0.75 + phase * 1.7);
    float width = 0.009 + 0.012 * (0.5 + 0.5 * sin(p.x + t));
    return exp(-abs(p.y - wave) / width);
}

void main() {
    vec2 tc = qt_TexCoord0;
    vec3 base = texture(source, tc).rgb;
    float I = clamp(intensity, 0.0, 1.0);

    if (I < 0.001) {
        fragColor = vec4(base, 1.0) * qt_Opacity;
        return;
    }

    float t = time;
    vec2 uv = (2.0 * tc - 1.0) * vec2(resolution.x / resolution.y, -1.0);

    // Wide-angle camera looking into a room: wall + reflective floor.
    vec3 ro = vec3(0.0, 0.12, 4.2);
    vec3 rd = normalize(vec3(uv.x * 0.92, uv.y * 0.72 - 0.12, -1.35));

    float wallT = (-4.2 - ro.z) / rd.z;
    float floorT = (-1.18 - ro.y) / rd.y;
    bool floorHit = rd.y < -0.001 && floorT > 0.0 && floorT < wallT;
    float hitT = floorHit ? floorT : wallT;
    vec3 hit = ro + rd * hitT;

    vec3 scene = vec3(0.003, 0.002, 0.009);
    if (hitT > 0.0 && hitT < 90.0) {
        if (floorHit) {
            // Perspective floor: z distance naturally compresses the pattern.
            scene = shadeHoneycomb(vec2(hit.x, hit.z), rd, true);
            float horizon = exp(-abs(hit.z) * 0.025);
            scene *= 0.68 + 0.32 * horizon;
        } else {
            scene = shadeHoneycomb(hit.xy, rd, false);
        }
    }

    // Strong horizon bloom and reflected neon pools on the floor.
    float horizonGlow = exp(-pow((tc.y - 0.735) * 9.0, 2.0));
    vec3 horizonColor = mix(vec3(0.25, 0.025, 1.0),
                            vec3(1.0, 0.012, 0.40), tc.x);
    scene += horizonColor * horizonGlow * 0.24;

    float floorGlow = floorHit
        ? exp(-abs(hit.z + 1.4) * 0.22) * exp(-abs(hit.x) * 0.18)
        : 0.0;
    scene += horizonColor * floorGlow * 0.10;

    // Two animated energy streams, with soft volumetric glow.
    vec2 ribbonUV = floorHit ? vec2(hit.x * 0.58, hit.z * 0.10)
                             : vec2(hit.x * 0.72, hit.y * 0.72);
    float r1 = energyRibbon(ribbonUV, t, 0.0);
    float r2 = energyRibbon(ribbonUV + vec2(0.0, 0.22), t * 0.82, 2.2) * 0.55;
    vec3 streamColor = mix(vec3(0.30, 0.025, 1.0),
                           vec3(1.0, 0.012, 0.48),
                           0.5 + 0.5 * sin(ribbonUV.x * 0.8 + t * 0.25));
    scene += streamColor * (r1 + r2) * (floorHit ? 0.38 : 0.72);

    // Sparse drifting sparks.
    vec2 grid = tc * vec2(56.0, 32.0);
    vec2 id = floor(grid);
    vec2 f = fract(grid) - 0.5;
    float rnd = hash21(id);
    vec2 drift = 0.18 * vec2(sin(t * 0.32 + rnd * 19.0),
                             cos(t * 0.25 + rnd * 23.0));
    float spark = (1.0 - smoothstep(0.0, 0.035, length(f - drift)))
                * step(0.982, rnd);
    scene += mix(vec3(0.38, 0.10, 1.0), vec3(1.0, 0.06, 0.52), rnd)
           * spark * (0.35 + 0.65 * sin(t * 2.0 + rnd * 31.0));

    // Soft atmospheric depth and restrained vignette.
    float fog = exp(-max(hitT, 0.0) * 0.035);
    scene = mix(vec3(0.008, 0.003, 0.020), scene, fog);
    float vignette = 1.0 - 0.27 * smoothstep(0.28, 1.22, length(uv));
    scene *= vignette;

    // Preserve a subdued trace of the original wallpaper underneath.
    vec3 col = mix(base * 0.16, scene, clamp(I * 0.94, 0.0, 1.0));
    col += base * 0.035;

    // Slight glow roll-off.
    col = col / (1.0 + col * 0.22);
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
