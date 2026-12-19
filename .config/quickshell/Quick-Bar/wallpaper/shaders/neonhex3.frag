#version 440

// NEON HONEYCOMB V3 — deep 3D hexagonal architecture.
// Raymarched scene: protruding honeycomb blocks, bevel light, floor,
// moving energy seams, reflections, soft shadows and ambient occlusion.
// Qt / Quickshell ShaderEffect uniforms preserved.
// (shader de Florian, 2026-12-18 ; ajouts : ligne #version, arête en max au lieu de min, bornes mur/sol)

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
const float MAX_DIST = 34.0;
const int MAX_STEPS = 76;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdHex2(vec2 p, float r) {
    p = abs(p);
    return max(dot(p, vec2(0.8660254038, 0.5)), p.y) - r;
}

// Signed distance to a hexagonal prism, with its axis along Z.
float sdHexPrism(vec3 p, float r, float halfDepth) {
    float d2 = sdHex2(p.xy, r);
    float dz = abs(p.z) - halfDepth;
    return length(max(vec2(d2, dz), 0.0)) + min(max(d2, dz), 0.0);
}

// A compact material record: x = distance, y = material ID,
// z = edge proximity, w = per-cell variation.
vec4 sceneMap(vec3 p) {
    vec4 result = vec4(100.0, 0.0, 0.0, 0.0);

    // Optimisation (même image) : loin du mur ou du sol, une borne simple suffit, sans évaluer les 27 prismes.
    // Mur : faces avant entre z = -3.25 et -2.82 ; sol : dalles jusqu'à y = -1.42 + 0.22.
    float wallBound = p.z + 2.80;
    float floorBound = p.y + 1.18;
    if (wallBound > 0.25 && floorBound > 0.25) return vec4(min(wallBound, floorBound), 0.0, 1.0, 0.0);

    // BACK WALL: staggered, individually raised hexagonal blocks.
    vec2 cellSize = vec2(1.02, 1.178);
    vec2 grid = p.xy / cellSize;
    vec2 baseID = floor(grid);

    if (wallBound <= 0.25) for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            vec2 id = baseID + vec2(float(i), float(j));
            vec2 center = vec2(
                id.x * cellSize.x,
                id.y * cellSize.y + mod(id.x, 2.0) * cellSize.y * 0.5
            );

            float rnd = hash21(id);
            float pulse = 0.5 + 0.5 * sin(time * 0.72 + rnd * 12.0);
            float radius = 0.535 + 0.018 * sin(rnd * 19.0);
            float depth = 0.12 + 0.26 * rnd + 0.035 * pulse;
            float frontZ = -3.25 + depth * 0.5;

            vec3 q = vec3(p.xy - center, p.z - frontZ);
            float d = sdHexPrism(q, radius, depth * 0.5);

            // Slightly round the hard corners and separate blocks by dark gaps.
            d -= 0.018;
            if (d < result.x) {
                // max : sur l'arête seulement si près du contour ET de la face avant (min allumait toute la face avant)
                float edge = max(abs(sdHex2(q.xy, radius)), abs(abs(q.z) - depth * 0.5));
                result = vec4(d, 1.0, edge, rnd);
            }
        }
    }

    // FLOOR: raised hexagonal plates in the XZ plane.
    // Repetition is evaluated in a small neighborhood around the ray point.
    vec2 floorCell = vec2(1.02, 1.178);
    vec2 fg = vec2(p.x / floorCell.x, p.z / floorCell.y);
    vec2 fbase = floor(fg);

    if (floorBound <= 0.25) for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            vec2 id = fbase + vec2(float(i), float(j));
            vec2 center = vec2(
                id.x * floorCell.x,
                id.y * floorCell.y + mod(id.x, 2.0) * floorCell.y * 0.5
            );
            float rnd = hash21(id + 81.7);
            float h = 0.075 + 0.12 * rnd
                    + 0.025 * sin(time * 0.8 + rnd * 15.0);
            vec2 local = vec2(p.x - center.x, p.z - center.y);
            float dh = max(sdHex2(local, 0.535), abs(p.y + 1.42) - h);
            if (dh < result.x) {
                result = vec4(dh - 0.012, 2.0,
                              abs(sdHex2(local, 0.535)), rnd);
            }
        }
    }

    // Thin dark architectural frame behind the raised wall modules.
    float back = abs(p.z + 3.12) - 0.055;
    if (back < result.x) result = vec4(back, 3.0, 0.0, 0.0);
    if (result.x > 99.0) result.x = min(wallBound, floorBound);     // aucune des deux zones évaluée

    return result;
}

vec3 calcNormal(vec3 p) {
    const float e = 0.0025;
    vec2 h = vec2(e, 0.0);
    return normalize(vec3(
        sceneMap(p + h.xyy).x - sceneMap(p - h.xyy).x,
        sceneMap(p + h.yxy).x - sceneMap(p - h.yxy).x,
        sceneMap(p + h.yyx).x - sceneMap(p - h.yyx).x
    ));
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = 1; i <= 5; ++i) {
        float h = 0.035 * float(i);
        float d = sceneMap(p + n * h).x;
        occ += (h - d) * weight;
        weight *= 0.68;
    }
    return clamp(1.0 - 2.4 * occ, 0.28, 1.0);
}

float softShadow(vec3 ro, vec3 rd, float mint, float maxt) {
    float res = 1.0;
    float t = mint;
    for (int i = 0; i < 13; ++i) {
        float h = sceneMap(ro + rd * t).x;
        if (h < 0.001) return 0.12;
        res = min(res, 10.0 * h / t);
        t += clamp(h, 0.025, 0.22);
        if (t > maxt) break;
    }
    return clamp(res, 0.12, 1.0);
}

vec3 neonPalette(float x) {
    vec3 violet = vec3(0.27, 0.018, 1.0);
    vec3 magenta = vec3(1.0, 0.012, 0.43);
    vec3 blue = vec3(0.04, 0.30, 1.0);
    vec3 c = mix(violet, magenta, smoothstep(-2.2, 2.2, x));
    return mix(c, blue, 0.13 * (0.5 + 0.5 * sin(x * 2.4)));
}

vec3 materialColor(vec3 p, vec3 n, vec3 rd, vec4 hit) {
    float matID = hit.y;
    float rnd = hit.w;
    float pulse = 0.5 + 0.5 * sin(time * 1.05 + rnd * 18.0);
    vec3 neon = neonPalette(p.x * 0.26 + rnd * 0.8);

    vec3 base = vec3(0.008, 0.006, 0.019);
    if (matID < 1.5) {
        // Metallic raised wall blocks.
        base = mix(vec3(0.009, 0.007, 0.024),
                   vec3(0.045, 0.018, 0.082), rnd * 0.75);
    } else if (matID < 2.5) {
        // Floor plates: slightly brighter, with longer reflections.
        base = mix(vec3(0.008, 0.006, 0.021),
                   vec3(0.028, 0.012, 0.060), rnd * 0.65);
    } else {
        base = vec3(0.003, 0.002, 0.010);
    }

    vec3 lightA = normalize(vec3(-0.65, 0.85, 0.70));
    vec3 lightB = normalize(vec3(0.75, 0.20, 0.55));
    float diffA = max(dot(n, lightA), 0.0);
    float diffB = max(dot(n, lightB), 0.0);
    vec3 viewDir = normalize(-rd);
    vec3 halfA = normalize(lightA + viewDir);
    float spec = pow(max(dot(n, halfA), 0.0), 52.0);

    float ao = calcAO(p, n);
    float shadow = softShadow(p + n * 0.018, lightA, 0.035, 2.0);
    vec3 col = base * (0.34 + 0.78 * diffA * shadow + 0.22 * diffB);
    col += neon * (0.035 + 0.10 * diffA);
    col += vec3(0.50, 0.30, 1.0) * spec * 0.55;

    // Emissive bevels: bright thin edges plus a broad colored halo.
    float edge = exp(-hit.z * 44.0);
    float edgeHalo = exp(-hit.z * 13.0);
    float edgeFlicker = 0.70 + 0.30 * pulse;
    col += neon * edge * 1.8 * edgeFlicker;
    col += neon * edgeHalo * 0.30;

    // Alternating edge accents create a designed, engineered pattern.
    float accentEdge = step(0.58, hash21(vec2(rnd * 91.0, floor(time * 0.45))));
    col += mix(vec3(0.06, 0.25, 1.0), vec3(1.0, 0.025, 0.38), accentEdge)
         * edge * 0.42;

    if (matID > 1.5 && matID < 2.5) {
        float fresnel = pow(1.0 - max(dot(n, viewDir), 0.0), 3.0);
        col += neon * (0.10 + fresnel * 0.30);
        // Long, soft pools of reflected neon on the floor.
        float pool = exp(-abs(p.z + 2.9) * 0.42)
                   * exp(-abs(p.x + 0.9 * sin(time * 0.22)) * 0.32);
        col += neon * pool * 0.20;
    }

    return col * ao;
}

vec3 renderScene(vec3 ro, vec3 rd) {
    float t = 0.0;
    vec4 hit = vec4(0.0);
    bool found = false;

    for (int i = 0; i < MAX_STEPS; ++i) {
        vec3 p = ro + rd * t;
        hit = sceneMap(p);
        if (hit.x < 0.0018) {
            found = true;
            break;
        }
        t += max(hit.x * 0.72, 0.008);
        if (t > MAX_DIST) break;
    }

    vec3 col = vec3(0.002, 0.002, 0.008);
    if (found) {
        vec3 p = ro + rd * t;
        vec3 n = calcNormal(p);
        col = materialColor(p, n, rd, hit);

        // Distance haze gives the wall a deep atmospheric falloff.
        float haze = 1.0 - exp(-t * 0.055);
        vec3 hazeColor = mix(vec3(0.035, 0.006, 0.13),
                             vec3(0.16, 0.008, 0.075),
                             smoothstep(-2.0, 2.0, p.x));
        col = mix(col, hazeColor, haze * 0.42);
    }

    // A soft horizontal light band behind the architecture.
    float band = exp(-pow((rd.y + 0.18) * 13.0, 2.0));
    col += mix(vec3(0.24, 0.025, 1.0), vec3(1.0, 0.012, 0.42),
               0.5 + 0.5 * rd.x) * band * 0.075;

    return col;
}

void main() {
    vec2 tc = qt_TexCoord0;
    vec3 base = texture(source, tc).rgb;
    float I = clamp(intensity, 0.0, 1.0);

    if (I < 0.001) {
        fragColor = vec4(base, 1.0) * qt_Opacity;
        return;
    }

    vec2 uv = (2.0 * tc - 1.0) * vec2(resolution.x / resolution.y, -1.0);
    float t = time;

    // Slow cinematic camera drift and subtle parallax.
    vec3 ro = vec3(0.12 * sin(t * 0.16),
                   0.08 + 0.045 * sin(t * 0.21),
                   4.65);
    vec3 target = vec3(0.0, -0.10, -2.7);
    vec3 forward = normalize(target - ro);
    vec3 right = normalize(cross(forward, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, forward);
    vec3 rd = normalize(forward * 1.55 + right * uv.x + up * uv.y);

    vec3 scene = renderScene(ro, rd);

    // Moving light ribbons in the open air, layered over the geometry.
    float waveY = 0.12 * sin(uv.x * 1.7 + t * 0.42)
                + 0.035 * sin(uv.x * 3.4 - t * 0.62);
    float ribbon = exp(-abs(uv.y - waveY) / 0.012);
    float ribbon2 = exp(-abs(uv.y - waveY - 0.105) / 0.022) * 0.42;
    vec3 ribbonCol = mix(vec3(0.30, 0.025, 1.0),
                         vec3(1.0, 0.012, 0.48),
                         0.5 + 0.5 * sin(uv.x * 1.3 + t * 0.28));
    scene += ribbonCol * (ribbon * 0.18 + ribbon2 * 0.08);

    // Sparse animated sparks.
    vec2 grid = tc * vec2(65.0, 38.0);
    vec2 id = floor(grid);
    vec2 f = fract(grid) - 0.5;
    float rnd = hash21(id);
    vec2 drift = 0.16 * vec2(sin(t * 0.31 + rnd * 21.0),
                             cos(t * 0.24 + rnd * 17.0));
    float spark = (1.0 - smoothstep(0.0, 0.032, length(f - drift)))
                * step(0.986, rnd);
    scene += mix(vec3(0.40, 0.12, 1.0), vec3(1.0, 0.05, 0.48), rnd)
           * spark * (0.35 + 0.65 * sin(t * 2.1 + rnd * 30.0));

    // Vignette and subtle color separation.
    float vignette = 1.0 - 0.24 * smoothstep(0.35, 1.28, length(uv));
    scene *= vignette;
    scene = scene / (1.0 + scene * 0.20);

    // Keep a faint trace of the original wallpaper beneath the full effect.
    vec3 col = mix(base * 0.12, scene, clamp(I, 0.0, 1.0));
    col += base * 0.025;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
