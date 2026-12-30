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
uniform float uSoft[9];
uniform float uMetal[9];
// 1: soft matt material, 2: suede.
uniform float uCloth[9];
uniform float uLine;
uniform mat3 uTurn;
uniform vec3 uMirror;
uniform vec2 uSeam;
uniform vec2 uRing;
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

// Soft material that scatters the light: no lamp is mirrored in it, it only gets slowly darker away from the light. Drawn flat like
// everything else, without a grain. `suede` 1: its nap catches a little more light at the edge.
vec3 cloth(vec3 base, vec3 n, float ao, float suede) {
    float turned = smoothstep(0.05, 0.95, 0.5 + 0.5 * dot(n, vec3(-0.313, -0.671, 0.671)));
    float shade = mix(mix(0.76, 0.86, suede), 1.02, turned) * mix(0.68, 1.0, smoothstep(0.0, 0.8, ao));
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

void main() {
    vec3 base = uColor[vPart];
    if (uLine > 0.0) {
        // On thin edges a sliver of a triangle can face away although the surface there does not: no line inside the model.
        if (normalize(vNormal).z > 0.12) discard;
        // Dark colours get a lighter outline, else they would melt into a dark page.
        float bright = dot(base, vec3(0.3, 0.6, 0.1));
        color = vec4(mix(mix(base, vec3(1.0), 0.22), base * vec3(0.72, 0.735, 0.77), smoothstep(0.30, 0.42, bright)), 1.0);
        return;
    }
    vec3 n = normalize(vNormal);
    if (uCloth[vPart] > 0.0) { color = vec4(cloth(base, n, vAo, uCloth[vPart] - 1.0), 1.0); return; }
    if (vPart == 5) {
        vec3 l = (vPos - vec3(CUP.xy, 0.0)) * uMirror;
        color = vec4(aluminium(base, n, vAo, dot(l, vec3(uTurn[0].y, uTurn[1].y, uTurn[2].y)) / 72.0), 1.0);
        return;
    }
    float facing = max(n.z, 0.02);
    vec3 r = vec3(2.0 * facing * n.xy, 2.0 * facing * n.z - 1.0);
    float light = (0.815 - 0.085 * n.y + 0.05 * facing + 0.02 * n.x) * (0.35 + 0.65 * vAo) * (0.86 + 0.14 * sqrt(facing));
    light = (light - 0.56) / 0.36;
    float lit = max(smoothstep(0.40, 0.60, light), 0.74 * (0.72 + 0.28 * smoothstep(0.0, 0.75, light)));
    // Anodised metal is matt: one long soft gradient in its own colour, no hard white light.
    float metal = uMetal[vPart];
    lit = mix(lit, smoothstep(-0.25, 1.05, light), metal);
    float gloss = uGloss[vPart];
    vec3 c = base;
    float sharp = fwidth(vPos.y);
    if (vPart == 0) {
        c = mix(c, vec3(0.70), clamp(0.5 + (uSeam.y - abs(vPos.y - uSeam.x)) / sharp, 0.0, 1.0));
        float ring = clamp(0.5 + (uRing.y - abs(vPos.y - uRing.x)) / sharp, 0.0, 1.0);
        c = mix(c, vec3(0.69), ring);
        gloss *= 1.0 - 0.7 * ring;
    }
    if (vPart == 6) {
        // Around the opening, in the cup's own tilted frame.
        vec2 l = vPos.xy - CUP.xy;
        float a = atan(dot(l, vec2(-CUP.w, CUP.z)), vPos.z);
        float deep = 1.0 - smoothstep(22.0, 33.0, vAcross);
        c = mix(c, uDeep, deep);
        c *= 1.0 - 0.17 * knit(vec2(a * 92.0 / 6.2831853, vAcross / 3.0)) * (1.0 - deep);
    } else if (vPart == 8) {
        c *= 1.0 - 0.15 * knit(vec2(vPos.z, vAcross) / 2.7);
    }
    c *= mix(vec3(0.896, 0.906, 0.932), vec3(1.0), lit);
    float satin = smoothstep(0.45, 2.6, room(r, 34.0));
    c = mix(c, mix(base, vec3(1.0), 0.42), satin * satin * metal);
    float sheen = smoothstep(1.6, 2.4, room(r, uSoft[vPart]) * (0.4 + 0.6 * vAo));
    color = vec4(mix(c, vec3(1.0), sheen * gloss), 1.0);
}
