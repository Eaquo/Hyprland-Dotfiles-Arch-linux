#version 440

// Neon Honeycomb — overlay 3D pour wallpaper / Quickshell ShaderEffect.
// Inspiré de l'ambiance néon violette et magenta : alvéoles en relief,
// sol réfléchissant, rubans d'énergie et particules en mouvement.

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

// Grille hexagonale à colonnes décalées. Retourne la distance au bord
// de la cellule la plus proche et son centre local.
float hexCell(vec2 p, float r, out vec2 local) {
    vec2 stepSize = vec2(1.5 * r, SQRT3 * r);
    vec2 base = floor(p / stepSize);
    float best = 1e5;
    local = vec2(0.0);

    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 id = base + vec2(float(x), float(y));
            vec2 center = vec2(id.x * stepSize.x,
                               id.y * stepSize.y + mod(id.x, 2.0) * 0.5 * stepSize.y);
            vec2 q = p - center;
            float d = sdHex(q, r * 0.91);
            if (d < best) {
                best = d;
                local = q;
            }
        }
    }
    return best;
}

vec3 neonPalette(float v) {
    vec3 violet = vec3(0.30, 0.035, 1.00);
    vec3 magenta = vec3(1.00, 0.015, 0.48);
    vec3 cyan = vec3(0.10, 0.70, 1.00);
    vec3 c = mix(violet, magenta, smoothstep(-0.2, 0.85, v));
    return mix(c, cyan, 0.12 * smoothstep(0.72, 1.0, sin(v * 5.0)));
}

vec3 honeycomb(vec2 p, float scale, float t, bool floorSurface) {
    p *= scale;
    p.x += floorSurface ? t * 0.035 : sin(t * 0.12) * 0.025;

    float r = floorSurface ? 0.48 : 0.43;
    vec2 local;
    float d = hexCell(p, r, local);

    float edge = 1.0 - smoothstep(-0.012, 0.025, abs(d));
    float innerLine = 1.0 - smoothstep(0.015, 0.055, abs(d + 0.055));
    float inset = smoothstep(-0.12, -0.02, d);
    float bevel = exp(-abs(d + 0.075) * 24.0);
    float cellShade = 0.5 + 0.5 * sin(floor(p.x / (r * 1.5)) * 1.7
                                    + floor(p.y / (r * SQRT3)) * 2.1);
    float pulse = 0.5 + 0.5 * sin(t * 1.25 + p.x * 0.75 + p.y * 0.48);
    float flow = 0.5 + 0.5 * sin(p.x * 1.7 - t * 0.7 + sin(p.y * 1.2));

    vec3 violet = vec3(0.30, 0.025, 1.0);
    vec3 pink = vec3(1.0, 0.015, 0.48);
    vec3 tint = mix(violet, pink, smoothstep(-1.0, 1.0, p.x * 0.20));
    tint = mix(tint, accent.rgb, 0.20);

    vec3 darkCell = vec3(0.008, 0.006, 0.022) * (0.65 + cellShade * 0.35);
    vec3 face = darkCell + tint * (0.035 + bevel * 0.16 + flow * 0.025);
    face += tint * edge * (floorSurface ? 1.15 : 1.65) * (0.48 + pulse * 0.52);
    face += vec3(0.48, 0.20, 1.0) * innerLine * 0.10;

    if (floorSurface) {
        // Reflet étiré sur le sol, plus lumineux près de l'horizon.
        float horizonFade = exp(-abs(p.y) * 0.055);
        face += tint * edge * horizonFade * 0.45;
        face *= 0.72 + 0.28 * pulse;
    }
    return face;
}

float ribbon(vec2 p, float t, float phase) {
    float y = 0.22 * sin(p.x * 1.15 + t * 0.62 + phase)
            + 0.075 * sin(p.x * 2.4 - t * 0.8 + phase * 1.7);
    float width = 0.012 + 0.009 * (0.5 + 0.5 * sin(p.x * 1.3 + t));
    return exp(-abs(p.y - y) / width);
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

    // Caméra en légère plongée : mur vertical au fond et sol en perspective.
    vec3 ro = vec3(0.0, 0.30, 4.8);
    vec3 rd = normalize(vec3(uv.x * 0.88, uv.y * 0.72 - 0.08, -1.55));

    float wallT = (-5.0 - ro.z) / rd.z;
    float floorT = (-1.48 - ro.y) / rd.y;
    bool onFloor = rd.y < -0.001 && floorT > 0.0 && floorT < wallT;
    float hitT = onFloor ? floorT : wallT;
    vec3 hit = ro + rd * hitT;

    vec3 scene = vec3(0.004, 0.003, 0.012);
    float fog = exp(-hitT * 0.055);

    if (hitT > 0.0 && hitT < 80.0) {
        if (onFloor) {
            vec2 floorUV = vec2(hit.x, hit.z);
            scene = honeycomb(floorUV, 1.05, t, true);
            float reflection = exp(-abs(hit.y + 1.48) * 2.0);
            scene += neonPalette(hit.x * 0.12 + t * 0.08)
                   * reflection * 0.035;
        } else {
            scene = honeycomb(hit.xy, 1.0, t, false);
        }
    }

    // Rubans lumineux qui traversent la scène, avec un léger mouvement latéral.
    vec2 ribbonUV = onFloor ? vec2(hit.x * 0.55, hit.z * 0.12)
                            : vec2(hit.x * 0.72, hit.y * 0.72);
    float r1 = ribbon(ribbonUV, t, 0.0);
    float r2 = ribbon(ribbonUV + vec2(0.0, 0.20), t * 0.82, 2.1) * 0.62;
    vec3 ribbonCol = mix(vec3(0.30, 0.04, 1.0),
                         vec3(1.0, 0.015, 0.52),
                         0.5 + 0.5 * sin(ribbonUV.x * 0.8 + t * 0.35));
    scene += ribbonCol * (r1 + r2) * (onFloor ? 0.55 : 0.85);

    // Particules fines et lumineuses en suspension.
    vec2 particleGrid = tc * vec2(48.0, 27.0);
    vec2 particleID = floor(particleGrid);
    vec2 particleF = fract(particleGrid) - 0.5;
    float rnd = hash21(particleID);
    vec2 drift = vec2(sin(t * 0.35 + rnd * 20.0),
                      cos(t * 0.27 + rnd * 17.0)) * 0.20;
    float particle = (1.0 - smoothstep(0.0, 0.045, length(particleF - drift)))
                   * step(0.965, rnd);
    scene += mix(vec3(0.42, 0.12, 1.0), vec3(1.0, 0.08, 0.58), rnd)
           * particle * (0.35 + 0.65 * sin(t * 2.0 + rnd * 30.0));

    // Brume lumineuse à la jonction du mur et du sol.
    float horizonGlow = exp(-pow((tc.y - 0.72) * 8.0, 2.0));
    scene += mix(vec3(0.24, 0.025, 1.0), vec3(1.0, 0.015, 0.42),
                 tc.x) * horizonGlow * 0.18;

    // Composition avec le wallpaper d'origine : l'image reste visible
    // dans les zones sombres, le shader apporte le relief et les néons.
    float sourceLum = dot(base, vec3(0.299, 0.587, 0.114));
    vec3 darkenedBase = base * 0.22;
    vec3 col = mix(darkenedBase, scene, clamp(I * fog + I * 0.22, 0.0, 1.0));
    col += base * (0.10 + sourceLum * 0.08) * (1.0 - I * 0.5);

    // Vignettage discret pour garder le centre lisible.
    float vignette = 1.0 - 0.22 * smoothstep(0.35, 1.15, length(uv));
    col *= vignette;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
