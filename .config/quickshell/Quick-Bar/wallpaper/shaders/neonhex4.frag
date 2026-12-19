#version 440

// NEON HONEYCOMB V4 — architecture cyberpunk en 3D.
// Base : V3 de Florian (neonhex3.frag : prismes raymarchés, ombres douces, occlusion, sol de dalles).
// V4 : blocs très en relief animés par une onde d'extrusion (pistons), biseaux chanfreinés métalliques qui
// reflètent les néons (environnement + Fresnel), ombres portées sous une lumière rasante, sol brillant qui
// reflète réellement le mur, néons d'arêtes sur une partie des blocs + balayage lumineux, caméra en travelling.
// Coût contenu : bornes mur/sol (pas d'évaluation des prismes loin des surfaces).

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

const float WALL_BACK = -3.4;     // fond du mur
const float MAX_OUT   = 2.0;      // avancée maximale d'un bloc
const float FLOOR_Y   = -1.55;    // sol
const float BEV       = 0.045;    // chanfrein des arêtes
const vec2  CELL      = vec2(1.02, 1.178);
// jonction sol / mur : plinthe en retrait + tube néon le long du pied du mur (pas de blocs dans le bas du mur)
const float WALL_MIN_Y = FLOOR_Y + 0.75;                        // premières alvéoles au-dessus de cette hauteur
const vec2  TUBE      = vec2(FLOOR_Y + 0.42, WALL_BACK + 0.30); // position (y, z) du tube néon, parallèle à x
float T;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdHex2(vec2 p, float r) {
    p = abs(p);
    return max(dot(p, vec2(0.8660254038, 0.5)), p.y) - r;
}

// prisme hexagonal d'axe Z, arêtes chanfreinées
float sdHexPrism(vec3 p, float r, float h) {
    float d2 = sdHex2(p.xy, r - BEV);
    float dz = abs(p.z) - (h - BEV);
    return length(max(vec2(d2, dz), 0.0)) + min(max(d2, dz), 0.0) - BEV;
}

vec2 cellCenter(vec2 id) { return vec2(id.x * CELL.x, id.y * CELL.y + mod(id.x, 2.0) * CELL.y * 0.5); }

// avancée d'un bloc : quelques colonnes très longues + onde d'extrusion qui parcourt le mur
float blockOut(vec2 id) {
    float r = hash21(id);
    float wave = 0.5 + 0.5 * sin(T * 0.55 + id.x * 0.45 - id.y * 0.32);
    return 0.15 + 1.35 * r * r * r + 0.42 * wave * wave * (0.4 + r);
}

// x : distance, y : matériau (1 mur, 2 sol, 3 fond), z : proximité d'arête, w : hasard de la cellule
vec4 sceneMap(vec3 p) {
    float wallBound = p.z - (WALL_BACK + MAX_OUT + 0.2);
    float floorBound = p.y - (FLOOR_Y + 0.12);
    if (wallBound > 0.3 && floorBound > 0.3) return vec4(min(wallBound, floorBound), 0.0, 1.0, 0.0);

    vec4 res = vec4(100.0, 0.0, 1.0, 0.0);
    if (wallBound <= 0.3) {
        vec2 base = floor(p.xy / CELL);
        for (int j = -1; j <= 1; ++j)
        for (int i = -1; i <= 1; ++i) {
            vec2 id = base + vec2(float(i), float(j));
            if (cellCenter(id).y < WALL_MIN_Y) continue;
            float h = blockOut(id) * 0.5;
            vec3 q = vec3(p.xy - cellCenter(id), p.z - (WALL_BACK + h));
            float d = sdHexPrism(q, 0.50, h);
            if (d < res.x) {
                // arête avant : près du contour ET de la face avant
                float edge = max(abs(sdHex2(q.xy, 0.50)), abs(q.z - h));
                res = vec4(d, 1.0, edge, hash21(id));
            }
        }
        float back = p.z - WALL_BACK;
        if (back < res.x) res = vec4(back, 3.0, 1.0, 0.0);
        // plinthe : bloc sombre en retrait au pied du mur
        vec2 pb = vec2(p.y - (FLOOR_Y + 0.18), p.z - (WALL_BACK + 0.14));
        float plinth = length(max(abs(pb) - vec2(0.18, 0.14), 0.0)) - 0.02;
        if (plinth < res.x) res = vec4(plinth, 3.0, 1.0, 0.0);
        // tube néon
        float tube = length(p.yz - TUBE) - 0.035;
        if (tube < res.x) res = vec4(tube, 4.0, 0.0, 0.0);
    }
    if (floorBound <= 0.3) {
        // sol : dalles hexagonales basses (la brillance vient du reflet)
        vec2 base = floor(p.xz / CELL);
        for (int j = -1; j <= 1; ++j)
        for (int i = -1; i <= 1; ++i) {
            vec2 id = base + vec2(float(i), float(j));
            vec2 l = p.xz - cellCenter(id);
            float rnd = hash21(id + 81.7);
            float hh = 0.03 + 0.05 * rnd;
            float d = max(sdHex2(l, 0.49), abs(p.y - FLOOR_Y) - hh) - 0.01;
            if (d < res.x) res = vec4(d, 2.0, abs(sdHex2(l, 0.49)), rnd);
        }
    }
    if (res.x > 99.0) res.x = min(wallBound, floorBound);
    return res;
}

vec3 calcNormal(vec3 p) {
    vec2 h = vec2(0.002, 0.0);
    return normalize(vec3(sceneMap(p + h.xyy).x - sceneMap(p - h.xyy).x,
                          sceneMap(p + h.yxy).x - sceneMap(p - h.yxy).x,
                          sceneMap(p + h.yyx).x - sceneMap(p - h.yyx).x));
}

float march(vec3 ro, vec3 rd, float tmax, int steps, out vec4 hit) {
    float t = 0.0;
    for (int i = 0; i < steps; ++i) {
        hit = sceneMap(ro + rd * t);
        if (hit.x < 0.0015) return t;
        t += clamp(hit.x * 0.8, 0.006, 0.45);       // pas plafonné : les blocs voisins peuvent avancer davantage
        if (t > tmax) break;
    }
    return -1.0;
}

float softShadow(vec3 ro, vec3 rd) {
    float res = 1.0, t = 0.04;
    for (int i = 0; i < 18; ++i) {
        float h = sceneMap(ro + rd * t).x;
        if (h < 0.001) return 0.08;
        res = min(res, 9.0 * h / t);
        t += clamp(h, 0.03, 0.3);
        if (t > 4.0) break;
    }
    return clamp(res, 0.08, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0, w = 1.0;
    for (int i = 1; i <= 4; ++i) {
        float h = 0.06 * float(i);
        occ += (h - sceneMap(p + n * h).x) * w;
        w *= 0.65;
    }
    return clamp(1.0 - 2.2 * occ, 0.25, 1.0);
}

vec3 neon(float x) {
    vec3 violet = vec3(0.27, 0.018, 1.0), magenta = vec3(1.0, 0.012, 0.43), blue = vec3(0.04, 0.30, 1.0);
    vec3 c = mix(violet, magenta, smoothstep(-3.0, 3.0, x));
    return mix(c, blue, 0.12 * (0.5 + 0.5 * sin(x * 1.7)));
}

// environnement vu par les surfaces métalliques : bande néon d'horizon + halo
vec3 envColor(vec3 r, float x) {
    float band = exp(-pow((r.y - 0.05) * 5.0, 2.0));
    return neon(x + r.x * 3.0) * (0.05 + 0.6 * band) + vec3(0.02, 0.01, 0.05) * max(r.y, 0.0);
}

vec3 shade(vec3 p, vec3 rd, vec4 hit, bool cheap) {
    float mat = hit.y, rnd = hit.w;
    if (mat > 3.5) return mix(neon(p.x * 0.35), vec3(1.0), 0.55) * 3.0;      // tube néon : émissif
    vec3 n = calcNormal(p);
    vec3 v = -rd;
    vec3 nc = neon(p.x * 0.35 + rnd * 0.6);

    vec3 L = normalize(vec3(-0.85, 0.55, 0.35));                 // lumière rasante : ombres portées longues
    float dif = max(dot(n, L), 0.0);
    float sh = cheap ? 1.0 : softShadow(p + n * 0.02, L);
    float ao = cheap ? 1.0 : calcAO(p, n);
    float fres = pow(1.0 - max(dot(n, v), 0.0), 4.0);
    vec3 r = reflect(rd, n);

    vec3 metal = mix(vec3(0.020, 0.014, 0.040), vec3(0.060, 0.030, 0.100), rnd);
    if (mat > 2.5) metal = vec3(0.006, 0.004, 0.014);
    vec3 col = metal * (0.25 + 1.1 * dif * sh);
    col += vec3(0.55, 0.40, 1.0) * pow(max(dot(r, L), 0.0), 40.0) * sh * 0.6;   // reflet spéculaire
    col += envColor(r, p.x * 0.3) * (0.25 + 0.75 * fres);                         // néons reflétés (métal)

    if (mat < 1.5) {
        // néons d'arête : ~40 % des blocs, scintillement lent + balayage qui traverse le mur
        float lit = step(0.6, fract(rnd * 7.13));
        float sweep = exp(-pow(fract((p.x - T * 0.9) / 14.0) * 14.0 - 7.0, 2.0) * 0.08);
        float edge = exp(-hit.z * 60.0), halo = exp(-hit.z * 14.0);
        float glow = lit * (0.7 + 0.3 * sin(T * 1.3 + rnd * 20.0)) + 0.18 + sweep * 0.9;
        col += nc * (edge * 2.2 + halo * 0.25) * glow;
        col += nc * sweep * 0.06;
    } else if (mat < 2.5) {
        col += nc * exp(-hit.z * 50.0) * 0.5;                    // joints lumineux du sol
    }
    return col * ao;
}

void main() {
    vec2 tc = qt_TexCoord0;
    vec3 base = texture(source, tc).rgb;
    float I = clamp(intensity, 0.0, 1.0);
    if (I < 0.001) { fragColor = vec4(base, 1.0) * qt_Opacity; return; }

    T = time;
    vec2 uv = (2.0 * tc - 1.0) * vec2(resolution.x / resolution.y, -1.0);

    // caméra en travelling : glisse le long du mur, monte et descend, avance et recule, léger roulis
    vec3 ro = vec3(3.2 * sin(T * 0.045), 0.25 + 0.45 * sin(T * 0.07), 3.4 + 0.9 * sin(T * 0.031));
    vec3 target = vec3(ro.x * 0.55 + 0.8 * sin(T * 0.06), -0.25, WALL_BACK);
    vec3 fw = normalize(target - ro);
    float roll = 0.05 * sin(T * 0.09);
    vec3 rt = normalize(cross(fw, vec3(sin(roll), cos(roll), 0.0)));
    vec3 up = cross(rt, fw);
    vec3 rd = normalize(fw * 1.45 + rt * uv.x + up * uv.y);

    vec4 hit;
    float t = march(ro, rd, 30.0, 110, hit);
    vec3 col = vec3(0.003, 0.002, 0.010);
    if (t > 0.0) {
        vec3 p = ro + rd * t;
        col = shade(p, rd, hit, false);
        if (hit.y > 1.5 && hit.y < 2.5) {
            // sol brillant : reflet réel du mur
            vec3 n = vec3(0.0, 1.0, 0.0);
            vec3 rr = reflect(rd, n);
            vec4 h2;
            float t2 = march(p + n * 0.03, rr, 16.0, 56, h2);
            float fres = 0.25 + 0.75 * pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
            if (t2 > 0.0) col += shade(p + n * 0.03 + rr * t2, rr, h2, true) * 0.65 * fres * exp(-t2 * 0.08);
        }
        // brume colorée en profondeur
        float haze = 1.0 - exp(-t * 0.05);
        col = mix(col, mix(vec3(0.05, 0.01, 0.16), vec3(0.18, 0.01, 0.09), smoothstep(-3.0, 3.0, p.x)), haze * 0.45);
    }
    // halo du tube néon dans l'air (distance du rayon à la ligne du tube, devant le premier obstacle)
    {
        vec2 o = ro.yz - TUBE, dd = rd.yz;
        float s = clamp(-dot(o, dd) / max(dot(dd, dd), 1e-4), 0.0, t > 0.0 ? t : 30.0);
        float dist = length(o + dd * s);
        vec3 tp = ro + rd * s;
        col += neon(tp.x * 0.35) * (exp(-dist * 9.0) * 0.55 + exp(-dist * 2.2) * 0.08);
    }
    // bande de lumière d'horizon
    col += neon(rd.x * 3.0) * exp(-pow((rd.y + 0.12) * 11.0, 2.0)) * 0.07;

    // étincelles (V3)
    vec2 g = tc * vec2(65.0, 38.0), id = floor(g), f = fract(g) - 0.5;
    float rnd = hash21(id);
    vec2 drift = 0.16 * vec2(sin(T * 0.31 + rnd * 21.0), cos(T * 0.24 + rnd * 17.0));
    float spark = (1.0 - smoothstep(0.0, 0.032, length(f - drift))) * step(0.986, rnd);
    col += neon((rnd - 0.5) * 6.0) * spark * (0.35 + 0.65 * sin(T * 2.1 + rnd * 30.0));

    col *= 1.0 - 0.24 * smoothstep(0.35, 1.3, length(uv));       // vignettage
    col = col / (1.0 + col * 0.25);                               // compression douce des hautes lumières
    vec3 outc = mix(base * 0.12, col, I) + base * 0.025;
    fragColor = vec4(outc, 1.0) * qt_Opacity;
}
