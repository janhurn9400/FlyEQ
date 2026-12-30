#include <metal_stdlib>
using namespace metal;

// The drawn look of the 3D models: light, gloss, outline and knit. Port of Android's model.vert and model.frag; change both.

struct ModelCorner { packed_short3 place; packed_short3 slope; uchar ao; uchar part; ushort across; };

/// Filled by ModelRenderer.swift, float4 only so that both sides agree about the layout.
struct ModelLook {
    float4 turn[3];
    float4 mirror;      // xyz, w: width of the outline, 0 for the model itself
    float4 middle;      // xyz, w: scale
    float4 lines;       // seam and ring: height and half width
    float4 opening;
    float4 color[9];    // w: gloss
    float4 surface[9];  // x: softness of the sheen, y: matt metal, z: 1 soft matt material, 2 suede
    float4 bend;        // the flap of the soft case: angle at its base, its two folds, how far it curls all along; all 0 = off
};

struct ModelPixel {
    float4 position [[position]];
    float3 normal;
    float3 place;
    float ao;
    float across;
    uint part [[flat]];
};

/// Lengths along the flap: up the back, one round bend in three pieces, down the front (tools/buds-models/smartcase.h, LONG).
constant float FLAP[5] = {8.0, 33.45, 40.2, 33.45, 44.0};

/// The sheet stands on its base at the origin, its front to the viewer.
static void roll(float4 bend, thread float3 &p, thread float3 &n) {
    if (all(bend == 0.0)) return;
    float s = -p.y, t = bend.x, up = 0.0, forward = 0.0, from = 0.0;
    for (int i = 0; i < 5; i++) {
        float k = max((i == 1 ? bend.y : i == 3 ? bend.z : i == 2 ? 0.2 * (bend.y + bend.z) : 0.0) / FLAP[i] + bend.w / 159.1, 1e-4);
        float to = t + k * (i == 4 ? s - from : min(s - from, FLAP[i]));
        up += (sin(to) - sin(t)) / k;
        forward += (cos(t) - cos(to)) / k;
        t = to;
        from += FLAP[i];
        if (s < from) break;
    }
    float3 along = float3(0, -cos(t), sin(t)), out = float3(0, sin(t), cos(t));
    p = float3(p.x, -up, forward) + out * p.z;
    n = float3(n.x, 0, 0) - along * n.y + out * n.z;
}

vertex ModelPixel modelVertex(uint id [[vertex_id]], constant ModelCorner *corners [[buffer(0)]], constant ModelLook &u [[buffer(1)]]) {
    ModelCorner c = corners[id];
    float3x3 turn = float3x3(u.turn[0].xyz, u.turn[1].xyz, u.turn[2].xyz);
    float3 p = float3(short3(c.place)) / 64.0 * u.mirror.xyz, n = float3(short3(c.slope)) / 32767.0 * u.mirror.xyz;
    roll(u.bend, p, n);
    p = turn * (p - u.middle.xyz);
    n = turn * n;
    p.xy += n.xy / max(length(n.xy), 0.3) * u.mirror.w;
    ModelPixel out;
    // y points down in the models.
    out.position = float4(p.x * u.middle.w, -p.y * u.middle.w, 0.5 - p.z / 800.0, 1.0);
    out.normal = n;
    out.place = float3(short3(c.place)) / 64.0;
    out.ao = float(c.ao) / 255.0;
    out.across = float(c.across) / 256.0;
    out.part = c.part;
    return out;
}

static float deg(float radians) { return radians * 57.29577951; }

// Middle of the left ear cup, cosine and sine of its tilt (from the mesh generator).
constant float4 CUP = float4(-77.8, 68.1, 0.8794, -0.4761);

static float lamp(float az, float el, float a, float w, float e0, float e1, float s) {
    return smoothstep(a - w - s, a - w + s, az) * (1.0 - smoothstep(a + w - s, a + w + s, az))
        * smoothstep(e0 - s, e0 + s, el) * (1.0 - smoothstep(e1 - s, e1 + s, el));
}

// The lamps stand still in the room while the model turns: that is where the sheen comes from.
static float room(float3 d, float soft) {
    float az = deg(atan2(d.x, d.z));
    float el = deg(asin(clamp(-d.y, -1.0, 1.0)));
    return 0.28 + 0.30 * smoothstep(-30.0, 70.0, el)
        + 4.2 * lamp(az, el, 56.0, 11.0, -34.0, 52.0, 6.0 + soft)
        + 3.0 * lamp(az, el, -60.0, 9.0, -30.0, 46.0, 6.0 + soft)
        + 2.2 * lamp(az, el, 103.0, 14.0, -60.0, 62.0, 10.0 + soft)
        + 1.9 * lamp(az, el, -103.0, 14.0, -60.0, 62.0, 10.0 + soft)
        + 3.4 * smoothstep(50.0 - soft, 66.0 + soft, el);
}

// The knit of cushions and headband: small dots in shifted rows, gone where they would be finer than the pixels.
static float knit(float2 g) {
    float2 w = fwidth(g);
    g.x += 0.5 * fmod(floor(g.y), 2.0);
    float hole = 1.0 - smoothstep(0.20, 0.36, length(fract(g) - 0.5));
    return hole * (1.0 - smoothstep(0.22, 0.50, max(w.x, w.y)));
}

// Soft material that scatters the light: no lamp is mirrored in it, it only gets slowly darker away from the light. Drawn flat like
// everything else, without a grain. `suede` 1: its nap catches a little more light at the edge.
static float3 cloth(float3 base, float3 n, float ao, float suede) {
    float turned = smoothstep(0.05, 0.95, 0.5 + 0.5 * dot(n, float3(-0.313, -0.671, 0.671)));
    float shade = mix(mix(0.76, 0.86, suede), 1.02, turned) * mix(0.68, 1.0, smoothstep(0.0, 0.8, ao));
    float edge = 1.0 - clamp(n.z, 0.0, 1.0);
    return mix(base * shade, mix(base, float3(1.0), 0.45), edge * edge * mix(0.06, 0.16, suede));
}

// Blasted, anodised aluminium: no lamp has an edge in it. What tells it from plastic is how far its own colour goes: a broad band of
// light where it faces the viewer, a dark one just before the edge, light again on the edge itself, and all of it darker towards the
// bottom. `low`: from the ear cup's upper end, -1, to its lower one, 1, as it stands in the room.
static float3 aluminium(float3 base, float3 n, float ao, float low) {
    float facing = clamp(dot(n, float3(-0.10, -0.24, 0.966)), 0.0, 1.0);
    float band = smoothstep(0.42, 1.0, facing), edge = 1.0 - smoothstep(0.04, 0.42, n.z);
    float fall = smoothstep(-1.1, 1.15, low);
    float shade = mix(0.76, 1.03, band) * mix(1.06, 0.84, fall) * mix(0.66, 1.0, smoothstep(0.05, 0.75, ao));
    float shine = band * band * band * mix(0.72, 0.10, fall) + edge * 0.34;
    return mix(base * shade, mix(base, float3(1.0), 0.78), shine * smoothstep(0.1, 0.75, ao));
}

fragment float4 modelFragment(ModelPixel in [[stage_in]], constant ModelLook &u [[buffer(1)]]) {
    float3 base = u.color[int(in.part)].xyz;
    if (u.mirror.w > 0.0) {
        // On thin edges a sliver of a triangle can face away although the surface there does not: no line inside the model.
        if (normalize(in.normal).z > 0.12) discard_fragment();
        // Dark colours get a lighter outline, else they would melt into a dark page.
        float bright = dot(base, float3(0.3, 0.6, 0.1));
        return float4(mix(mix(base, float3(1.0), 0.22), base * float3(0.72, 0.735, 0.77), smoothstep(0.30, 0.42, bright)), 1.0);
    }
    float3 n = normalize(in.normal);
    float soft = u.surface[int(in.part)].z;
    if (soft > 0.0) return float4(cloth(base, n, in.ao, soft - 1.0), 1.0);
    if (int(in.part) == 5) {
        float3 l = (in.place - float3(CUP.xy, 0.0)) * u.mirror.xyz;
        return float4(aluminium(base, n, in.ao, dot(l, float3(u.turn[0].y, u.turn[1].y, u.turn[2].y)) / 72.0), 1.0);
    }
    float facing = max(n.z, 0.02);
    float3 r = float3(2.0 * facing * n.xy, 2.0 * facing * n.z - 1.0);
    float light = (0.815 - 0.085 * n.y + 0.05 * facing + 0.02 * n.x) * (0.35 + 0.65 * in.ao) * (0.86 + 0.14 * sqrt(facing));
    light = (light - 0.56) / 0.36;
    float lit = max(smoothstep(0.40, 0.60, light), 0.74 * (0.72 + 0.28 * smoothstep(0.0, 0.75, light)));
    // Anodised metal is matt: one long soft gradient in its own colour, no hard white light.
    float metal = u.surface[int(in.part)].y;
    lit = mix(lit, smoothstep(-0.25, 1.05, light), metal);
    float gloss = u.color[int(in.part)].w;
    float3 c = base;
    float sharp = fwidth(in.place.y);
    if (int(in.part) == 0) {
        c = mix(c, float3(0.70), clamp(0.5 + (u.lines.xy.y - abs(in.place.y - u.lines.xy.x)) / sharp, 0.0, 1.0));
        float ring = clamp(0.5 + (u.lines.zw.y - abs(in.place.y - u.lines.zw.x)) / sharp, 0.0, 1.0);
        c = mix(c, float3(0.69), ring);
        gloss *= 1.0 - 0.7 * ring;
    }
    if (int(in.part) == 6) {
        // Around the opening, in the cup's own tilted frame.
        float2 l = in.place.xy - CUP.xy;
        float a = atan2(dot(l, float2(-CUP.w, CUP.z)), in.place.z);
        float deep = 1.0 - smoothstep(22.0, 33.0, in.across);
        c = mix(c, u.opening.xyz, deep);
        c *= 1.0 - 0.17 * knit(float2(a * 92.0 / 6.2831853, in.across / 3.0)) * (1.0 - deep);
    } else if (int(in.part) == 8) {
        c *= 1.0 - 0.15 * knit(float2(in.place.z, in.across) / 2.7);
    }
    c *= mix(float3(0.896, 0.906, 0.932), float3(1.0), lit);
    float satin = smoothstep(0.45, 2.6, room(r, 34.0));
    c = mix(c, mix(base, float3(1.0), 0.42), satin * satin * metal);
    float sheen = smoothstep(1.6, 2.4, room(r, u.surface[int(in.part)].x) * (0.4 + 0.6 * in.ao));
    return float4(mix(c, float3(1.0), sheen * gloss), 1.0);
}
