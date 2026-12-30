#version 300 es
precision highp float;
in vec3 vNormal;
in float vAo;
in vec3 vPos;
in float vAcross;
flat in int vPart;
uniform vec3 uColor[9];
uniform vec3 uDeep;
uniform float uGloss[9];
// 1: soft matt material, 2: suede.
uniform float uCloth[9];
uniform float uLine;
// 0 drawn, 1 lit.
uniform float uLight;
uniform mat3 uTurn;
uniform vec3 uMirror;
out vec4 color;

// Middle of the left ear cup, cosine and sine of its tilt (from the mesh generator).
const vec4 CUP = vec4(-77.8, 68.1, 0.8794, -0.4761);

float lamp(float az, float el, float a, float w, float e0, float e1, float s) {
    return smoothstep(a - w - s, a - w + s, az) * (1.0 - smoothstep(a + w - s, a + w + s, az))
        * smoothstep(e0 - s, e0 + s, el) * (1.0 - smoothstep(e1 - s, e1 + s, el));
}

// The lamps stand still in the room while the model turns: that is where the sheen comes from.
float room(vec3 d, float soft) {
    float az = degrees(atan(d.x, d.z));
    float el = degrees(asin(clamp(-d.y, -1.0, 1.0)));
    return 0.28 + 0.30 * smoothstep(-30.0, 70.0, el)
        + 4.2 * lamp(az, el, 56.0, 11.0, -34.0, 52.0, 6.0 + soft)
        + 3.0 * lamp(az, el, -60.0, 9.0, -30.0, 46.0, 6.0 + soft)
        + 2.2 * lamp(az, el, 103.0, 14.0, -60.0, 62.0, 10.0 + soft)
        + 1.9 * lamp(az, el, -103.0, 14.0, -60.0, 62.0, 10.0 + soft)
        + 3.4 * smoothstep(50.0 - soft, 66.0 + soft, el);
}

// The knit of cushions and headband: small dots in shifted rows, gone where they would be finer than the pixels.
float knit(vec2 g) {
    vec2 w = fwidth(g);
    g.x += 0.5 * mod(floor(g.y), 2.0);
    float hole = 1.0 - smoothstep(0.20, 0.36, length(fract(g) - 0.5));
    return hole * (1.0 - smoothstep(0.22, 0.50, max(w.x, w.y)));
}

// How far a surface is turned to the light, which stands to the upper left of the viewer.
float litside(vec3 n) { return smoothstep(0.05, 0.95, 0.5 + 0.5 * dot(n, vec3(-0.313, -0.671, 0.671))); }

// ---- Lit: as the real thing looks, once it is lifted from the page ----

// Soft material that scatters the light: no lamp is mirrored in it, it only gets slowly darker away from the light. `suede` 1: its nap catches a little more light at the edge.
vec3 cloth(vec3 base, vec3 n, float ao, float suede) {
    float shade = mix(mix(0.76, 0.86, suede), 1.02, litside(n)) * mix(0.68, 1.0, smoothstep(0.0, 0.8, ao));
    float edge = 1.0 - clamp(n.z, 0.0, 1.0);
    return mix(base * shade, mix(base, vec3(1.0), 0.45), edge * edge * mix(0.06, 0.16, suede));
}

// Blasted, anodised aluminium: no lamp has an edge in it. What tells it from plastic is how far its own colour goes: a broad band of
// light where it faces the viewer, a dark one just before the edge, light again on the edge itself, and all of it darker towards the
// bottom. `low`: from the ear cup's upper end, -1, to its lower one, 1, as it stands in the room.
vec3 aluminium(vec3 base, vec3 n, float ao, float low) {
    float facing = clamp(dot(n, vec3(-0.10, -0.24, 0.966)), 0.0, 1.0);
    float band = smoothstep(0.42, 1.0, facing), edge = 1.0 - smoothstep(0.04, 0.42, n.z);
    float fall = smoothstep(-1.1, 1.15, low);
    float shade = mix(0.76, 1.03, band) * mix(1.06, 0.84, fall) * mix(0.66, 1.0, smoothstep(0.05, 0.75, ao));
    float shine = band * band * band * mix(0.72, 0.10, fall) + edge * 0.34;
    return mix(base * shade, mix(base, vec3(1.0), 0.78), shine * smoothstep(0.1, 0.75, ao));
}

// Plastic mirrors the lamps, silicone is matt and lets a little light through, the knit has soft shadows only.
vec3 solid(vec3 c, vec3 n, float ao, int part, float gloss, bool satin) {
    float facing = max(n.z, 0.02), edge = pow(1.0 - facing, 3.0);
    vec3 shade = mix(vec3(0.62, 0.64, 0.69), vec3(1.02), litside(n)) * mix(0.55, 1.0, smoothstep(0.0, 0.85, ao));
    if (part == 6 || part == 8) return c * mix(shade, vec3(1.0), 0.15) + 0.05 * edge;
    if (part == 1) {
        float glow = smoothstep(0.55, 1.0, dot(n, vec3(-0.30, -0.55, 0.78)));
        // Deep in the opening and under the rim no light comes back.
        return (c * 0.95 * mix(shade, vec3(0.97), 0.28) + 0.05 * glow + 0.05 * (1.0 - facing) * (1.0 - facing)) * mix(0.42, 1.0, smoothstep(0.0, 0.42, ao));
    }
    vec3 r = vec3(2.0 * facing * n.xy, 2.0 * facing * n.z - 1.0);
    // Polished metal is as bright as what it mirrors, satin metal only hints at it.
    if (part == 3) return c * (satin ? mix(0.80, 1.16, smoothstep(0.2, 3.0, room(r, 16.0))) : mix(0.42, 1.45, smoothstep(0.25, 2.2, room(r, 5.0)))) * mix(0.55, 1.0, smoothstep(0.0, 0.7, ao));
    float lamps = smoothstep(0.9, 3.6, room(r, 9.0)) * mix(0.45, 0.9, edge) * smoothstep(0.2, 0.8, ao);
    return mix(c * 0.97 * shade, vec3(1.0), clamp(lamps * gloss, 0.0, 1.0));
}

// ---- Drawn: at rest on the page, calm surfaces without any sheen. Where parts meet there is a clear shadow, so that they stay apart ----

vec3 drawn(vec3 c, vec3 n, float ao, int part, float low) {
    if (part == 5) {
        vec3 cool = vec3(0.93, 0.95, 1.0);
        vec3 d = mix(c * 1.02, c * 0.88 * cool, smoothstep(-1.1, 1.15, low));
        d = mix(d, c * 0.68 * cool, 1.0 - smoothstep(0.15, 0.62, ao));
        float rim = (1.0 - smoothstep(0.20, 0.34, n.z)) * smoothstep(0.4, 0.8, ao);
        return mix(d, mix(c, vec3(1.0), 0.45), rim * 0.65);
    }
    if (part == 7) return c * mix(vec3(0.86, 0.87, 0.895), vec3(1.0), litside(n) * smoothstep(0.05, 0.60, ao));
    if (part < 2) {
        // White plastic and silicone, as calm as the ear cups: evenly a little darker towards the bottom, whatever the shape, as in a
        // symbol. Only surfaces far from the light and the places where parts meet stand out.
        vec3 tone = mix(vec3(1.0), vec3(0.90, 0.91, 0.935), smoothstep(-1.0, 1.15, low)) * mix(vec3(0.93, 0.94, 0.965), vec3(1.0), smoothstep(0.05, 0.38, litside(n)));
        tone *= mix(vec3(0.64, 0.66, 0.71), vec3(1.0), smoothstep(0.10, 0.85, ao));
        return c * (part == 1 ? tone * vec3(0.93, 0.94, 0.965) : tone);
    }
    float dark = part == 6 || part == 8 ? 0.84 : 0.90;
    vec3 tone = mix(vec3(dark, dark + 0.015, dark + 0.045), vec3(1.0), litside(n));
    tone *= mix(vec3(0.74, 0.76, 0.81), vec3(1.0), smoothstep(0.12, 0.62, ao));
    return c * tone;
}

void main() {
    int part = vPart;
    vec3 base = uColor[part];
    if (uLine > 0.0) {
        // On thin edges a sliver of a triangle can face away although the surface there does not: no line inside the model.
        if (normalize(vNormal).z > 0.12) discard;
        // Dark colours get a lighter outline, else they would melt into a dark page.
        float bright = dot(base, vec3(0.3, 0.6, 0.1));
        color = vec4(mix(mix(base, vec3(1.0), 0.22), base * vec3(0.72, 0.735, 0.77), smoothstep(0.30, 0.42, bright)), 1.0);
        return;
    }
    vec3 n = normalize(vNormal), c = base;
    float gloss = uGloss[part], low = 0.0;
    if (part < 2) low = dot(vPos * uMirror, vec3(uTurn[0].y, uTurn[1].y, uTurn[2].y)) / 90.0;
    if (part == 2 && vAcross > 0.5) {
        // A fine grille, its dots counted from the front (1) or from above (2). Only once it is lifted.
        c *= 1.0 + uLight * (0.3 - 0.75 * knit((vAcross > 1.5 ? vPos.xz : vPos.xy) / 1.25));
    } else if (part == 5) {
        vec3 l = (vPos - vec3(CUP.xy, 0.0)) * uMirror;
        low = dot(l, vec3(uTurn[0].y, uTurn[1].y, uTurn[2].y)) / 72.0;
    } else if (part == 6) {
        // Around the opening, in the cup's own tilted frame.
        vec2 l = vPos.xy - CUP.xy;
        float a = atan(dot(l, vec2(-CUP.w, CUP.z)), vPos.z);
        float deep = 1.0 - smoothstep(22.0, 33.0, vAcross);
        c = mix(c, uDeep, deep);
        c *= 1.0 - 0.17 * knit(vec2(a * 92.0 / 6.2831853, vAcross / 3.0)) * (1.0 - deep);
    } else if (part == 8) {
        c *= 1.0 - 0.15 * knit(vec2(vPos.z, vAcross) / 2.7);
    }
    float cloths = uCloth[part];
    vec3 rest = uLight < 1.0 ? drawn(c, n, vAo, part, low) : c, lit = c;
    if (uLight > 0.0) lit = cloths > 0.0 ? cloth(c, n, vAo, cloths - 1.0) : part == 5 ? aluminium(c, n, vAo, low) : solid(c, n, vAo, part, gloss, abs(vAcross - 1.0) < 0.5);
    color = vec4(mix(rest, lit, uLight), 1.0);
}
