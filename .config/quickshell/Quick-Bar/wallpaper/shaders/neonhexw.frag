#version 440

// Neon Honeycomb 3D (couleurs wallust) — d'après le shader « Neon Honeycomb » de Florian (neonhex.frag) et son image de référence :
// mur de prismes hexagonaux en relief (calculé en volume, hauteurs qui respirent), quelques alvéoles allumées en
// néon violet → magenta, sol brillant qui reflète le mur, rubans d'énergie et particules (repris de neonhex.frag).
// WALLUST = true : couleurs = accent wallust au lieu du violet / magenta.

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

const bool  WALLUST = true;
const float WALLZ   = -2.6;      // fond du mur
const float HS      = 1.15;      // taille d'une alvéole (monde)
const float FLOORY  = -1.65;     // hauteur du sol
float T;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// distance hexagonale (0,5 = bord) et pavage : xy = position dans l'alvéole, zw = identifiant
float hexDist(vec2 p) { p = abs(p); return max(dot(p, vec2(0.5, 0.8660254)), p.x); }
vec4 hexGrid(vec2 uv) {
    vec2 r = vec2(1.0, 1.7320508), h = r * 0.5;
    vec2 a = mod(uv, r) - h, b = mod(uv - h, r) - h;
    vec2 gv = dot(a, a) < dot(b, b) ? a : b;
    return vec4(gv, uv - gv);
}

float cellH(vec2 id) {                       // avancée du prisme, quelques-uns très en relief, respiration lente
    float h = hash21(id * 0.37 + 3.1);
    return 0.06 + 1.05 * h * h * h + 0.07 * sin(T * 0.55 + h * 12.0);
}

vec3 palette(float x) {
    vec3 violet = vec3(0.30, 0.03, 1.00), magenta = vec3(1.00, 0.02, 0.48);
    vec3 c = mix(violet, magenta, smoothstep(-5.0, 5.0, x));
    if (WALLUST) {
        vec3 a = accent.rgb / max(0.001, max(accent.r, max(accent.g, accent.b)));   // accent à pleine luminosité
        c = mix(a, mix(a, vec3(1.0), 0.35), smoothstep(-5.0, 5.0, x));
    } else c = mix(c, accent.rgb, 0.15);
    return c;
}

float mapWall(vec3 p, out vec4 g) {
    g = hexGrid(p.xy / HS);
    float d2 = (hexDist(g.xy) - 0.46) * HS;
    float dz = p.z - (WALLZ + cellH(g.zw));
    return min(max(d2, dz), p.z - WALLZ);
}

float marchWall(vec3 ro, vec3 rd, float tmax, int steps, out vec4 g) {
    float t = 0.0;
    float sxy = max(length(rd.xy), 1e-3);
    for (int i = 0; i < steps; i++) {
        float d = mapWall(ro + rd * t, g);
        if (d < 0.002) return t;
        // jamais au-delà du bord de l'alvéole en un pas : le prisme voisin peut être plus haut
        float edgeDist = (0.5 - hexDist(g.xy)) * HS * 0.866;
        t += clamp(min(d, (edgeDist + 0.004) / sxy), 0.003, 1.0);
        if (t > tmax) break;
    }
    return -1.0;
}

// normale exacte (pas de différences finies : les faces latérales sont pile sur la frontière entre deux alvéoles)
vec3 normalWall(vec3 p, vec4 g) {
    float top = WALLZ + cellH(g.zw);
    vec2 q = g.xy, a = abs(q);
    float side = max(a.x, dot(a, vec2(0.5, 0.8660254)));
    if (p.z > top - 0.004 || p.z < WALLZ + 0.004 || side < 0.455) return vec3(0.0, 0.0, 1.0);   // face avant ou fond
    vec2 n2 = a.x > dot(a, vec2(0.5, 0.8660254)) ? vec2(sign(q.x), 0.0) : vec2(0.5 * sign(q.x), 0.8660254 * sign(q.y));
    return vec3(n2, 0.0);
}

vec3 shadeWall(vec3 p, vec3 rd, vec4 g) {
    vec3 n = normalWall(p, g);
    vec2 id = g.zw;
    float rnd = hash21(id + 7.7);
    float lit = step(0.74, rnd);                                   // ~1 alvéole sur 4 allumée
    float pulse = 0.55 + 0.45 * sin(T * 1.3 + rnd * 25.0);
    vec3 tint = palette(p.x);

    float front = smoothstep(0.55, 0.9, n.z);
    float hd = hexDist(g.xy);
    float rimF = smoothstep(0.03, 0.0, 0.46 - hd) * front;        // contour de la face avant
    float topZ = WALLZ + cellH(id);
    float rimS = smoothstep(0.05, 0.0, topZ - p.z) * (1.0 - front); // arête avant des faces latérales
    float edge = max(rimF, rimS);

    vec3 col = vec3(0.010, 0.007, 0.024) * (0.6 + 0.4 * n.y + 0.3 * front);
    col += tint * edge * mix(0.16, 2.4 * pulse, lit);
    col += tint * lit * front * 0.05 * pulse;                       // face allumée légèrement teintée
    // reflet spéculaire d'une lumière en haut à gauche
    col += tint * 0.10 * pow(max(dot(reflect(rd, n), normalize(vec3(-0.4, 0.6, 0.7))), 0.0), 18.0);
    return col;
}

float ribbon(vec2 p, float t, float phase) {                       // neonhex.frag
    float y = 0.22 * sin(p.x * 1.15 + t * 0.62 + phase) + 0.075 * sin(p.x * 2.4 - t * 0.8 + phase * 1.7);
    float width = 0.012 + 0.009 * (0.5 + 0.5 * sin(p.x * 1.3 + t));
    return exp(-abs(p.y - y) / width);
}

void main() {
    vec2 tc = qt_TexCoord0;
    vec3 base = texture(source, tc).rgb;
    float I = clamp(intensity, 0.0, 1.0);
    if (I < 0.001) { fragColor = vec4(base, 1.0) * qt_Opacity; return; }

    T = time;
    vec2 uv = (2.0 * tc - 1.0) * vec2(resolution.x / resolution.y, -1.0);

    // caméra : légère plongée, dérive latérale lente
    vec3 ro = vec3(sin(T * 0.07) * 0.6, 0.15, 4.2);
    vec3 rd = normalize(vec3(uv.x * 0.9, uv.y * 0.75 - 0.06, -1.6));

    vec4 g;
    float tw = marchWall(ro, rd, 30.0, 160, g);
    float tf = rd.y < -0.001 ? (FLOORY - ro.y) / rd.y : 1e9;
    vec3 scene = vec3(0.004, 0.003, 0.012);
    float hitT = tw > 0.0 ? tw : 30.0;

    if (tf > 0.0 && (tw < 0.0 || tf < tw)) {
        // sol brillant : grille d'alvéoles discrète + reflet du mur
        vec3 p = ro + rd * tf;
        hitT = tf;
        vec4 fg = hexGrid(p.xz / 1.0);
        float line = smoothstep(0.03, 0.0, 0.48 - hexDist(fg.xy));
        scene = vec3(0.006, 0.004, 0.016) + palette(p.x) * line * 0.10;
        vec3 rr = reflect(rd, vec3(0.0, 1.0, 0.0));
        vec4 g2;
        float t2 = marchWall(p + rr * 0.01, rr, 20.0, 90, g2);
        float fres = 0.35 + 0.65 * pow(1.0 - abs(rd.y), 4.0);
        if (t2 > 0.0) scene += shadeWall(p + rr * (t2 + 0.01), rr, g2) * 0.55 * fres * exp(-t2 * 0.12);
    } else if (tw > 0.0) {
        scene = shadeWall(ro + rd * tw, rd, g);
    }
    scene *= exp(-max(hitT - 4.0, 0.0) * 0.06);                     // brume au loin

    // rubans d'énergie (neonhex.frag), en surimpression à l'écran
    float r1 = ribbon(vec2(uv.x * 0.9, uv.y * 1.2 + 0.25), T, 0.0);
    float r2 = ribbon(vec2(uv.x * 0.9, uv.y * 1.2 + 0.05), T * 0.82, 2.1) * 0.6;
    scene += palette(uv.x * 4.0) * (r1 + r2) * 0.7;

    // particules (neonhex.frag)
    vec2 pg = tc * vec2(48.0, 27.0), pid = floor(pg), pf = fract(pg) - 0.5;
    float rnd = hash21(pid);
    vec2 drift = vec2(sin(T * 0.35 + rnd * 20.0), cos(T * 0.27 + rnd * 17.0)) * 0.20;
    float part = (1.0 - smoothstep(0.0, 0.045, length(pf - drift))) * step(0.965, rnd);
    scene += palette((rnd - 0.5) * 10.0) * part * (0.35 + 0.65 * sin(T * 2.0 + rnd * 30.0));

    // composition : la scène domine, le fond d'écran reste deviné dans les zones sombres
    vec3 col = mix(base * 0.3, scene * 1.25, clamp(I * 1.15, 0.0, 1.0)) + base * 0.05 * (1.0 - I);
    col *= 1.0 - 0.25 * smoothstep(0.5, 1.4, length(uv));           // vignettage
    fragColor = vec4(col, 1.0) * qt_Opacity;
}
