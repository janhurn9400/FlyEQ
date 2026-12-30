#include <metal_stdlib>
using namespace metal;

// The looks of the 3D models: drawn while at rest on the page, lit like the real thing once lifted. Port of Android's model.vert and model.frag; change both.

struct ModelCorner { packed_short3 place; packed_short3 slope; uchar ao; uchar part; ushort across; };

/// Filled by ModelRenderer.swift, float4 only so that both sides agree about the layout.
struct ModelLook {
    float4 turn[3];
    float4 mirror;      // xyz, w: width of the outline, 0 for the model itself
    float4 middle;      // xyz, w: scale
    float4 opening;
    float4 color[9];    // w: gloss
    float4 surface[9];  // x: 1 soft matt material, 2 suede
    float4 bend;        // the flap of the soft case: angle at its base, its two folds, how far it curls all along; all 0 = off
    float4 light;       // x: 0 drawn, 1 lit
    float4 wear;        // the headphones on a head: how far the arms go out, how far the ear cups turn, how flat the cushions are, 1 = an ear cup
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

// Middle of the left ear cup, cosine and sine of its tilt (from the mesh generator).
constant float4 CUP = float4(-77.8, 68.1, 0.8794, -0.4761);
/// Where the metal rod ends in the left ear cup, and the top of the headband.
constant float2 HINGE = float2(-113.0, 17.0);
constant float TOP = -134.0;

/// The left half on a head, in the mesh's own place. The headband bends like a spring, more and more towards its end, and gets a
/// little lower as it opens; the ear cup turns on its rod, and its cushion is pressed flat against the head.
static void wearing(float4 wear, uint part, thread float3 &p, thread float3 &n) {
    if (all(wear.xyz == 0.0)) return;
    if (wear.w < 0.5) {
        float t = max((p.y - TOP) / (HINGE.y - TOP), 0.0), k = 1.6;
        // Straight on below the hinge. The middle stays where it is: there the two halves meet.
        float far = t < 1.0 ? pow(t, k) : 1.0 + k * (t - 1.0), slope = k * pow(min(t, 1.0), k - 1.0) / (HINGE.y - TOP);
        p.x -= wear.x * far * smoothstep(0.0, 24.0, -p.x);
        p.y += 0.22 * wear.x * (1.0 - min(t, 1.0));
        n = normalize(float3(n.x, n.y + wear.x * slope * n.x, n.z));
        return;
    }
    if (part == 6) {
        // Across the ear cup, towards the head; the cushion begins at 12 and is 30 thick.
        float3 across = float3(CUP.z, CUP.w, 0.0), from = float3(CUP.xy, 0.0);
        float s = dot(p - from, across), a = max(s - 12.0, 0.0), thin = 1.0 - wear.z;
        float3 side = p - from - across * s;
        // What it loses in height goes to the sides, and it sinks into the ear cup a little.
        p = from + side * (1.0 + 0.14 * wear.z * sin(min(a / 30.0, 1.0) * 3.14159)) + across * (s - (a + 9.0) * wear.z);
        float up = dot(n, across);
        n = normalize(n - across * up + across * up / thin);
    }
    float c = cos(wear.y), s = sin(wear.y);
    float2 d = p.xy - HINGE;
    p.xy = HINGE + float2(c * d.x - s * d.y, s * d.x + c * d.y) - float2(wear.x, 0.0);
    n.xy = float2(c * n.x - s * n.y, s * n.x + c * n.y);
}

vertex ModelPixel modelVertex(uint id [[vertex_id]], constant ModelCorner *corners [[buffer(0)]], constant ModelLook &u [[buffer(1)]]) {
    ModelCorner c = corners[id];
    float3x3 turn = float3x3(u.turn[0].xyz, u.turn[1].xyz, u.turn[2].xyz);
    float3 p = float3(short3(c.place)) / 64.0, n = float3(short3(c.slope)) / 32767.0;
    wearing(u.wear, c.part, p, n);
    p *= u.mirror.xyz;
    n *= u.mirror.xyz;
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

// How far a surface is turned to the light, which stands to the upper left of the viewer.
static float litside(float3 n) { return smoothstep(0.05, 0.95, 0.5 + 0.5 * dot(n, float3(-0.313, -0.671, 0.671))); }

// ---- Lit: as the real thing looks, once it is lifted from the page ----

// Soft material that scatters the light: no lamp is mirrored in it, it only gets slowly darker away from the light. `suede` 1: its nap catches a little more light at the edge.
static float3 cloth(float3 base, float3 n, float ao, float suede) {
    float shade = mix(mix(0.76, 0.86, suede), 1.02, litside(n)) * mix(0.68, 1.0, smoothstep(0.0, 0.8, ao));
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

// Plastic mirrors the lamps, silicone is matt and lets a little light through, the knit has soft shadows only.
static float3 solid(float3 c, float3 n, float ao, int part, float gloss, bool satin) {
    float facing = max(n.z, 0.02), edge = pow(1.0 - facing, 3.0);
    float3 shade = mix(float3(0.62, 0.64, 0.69), float3(1.02), litside(n)) * mix(0.55, 1.0, smoothstep(0.0, 0.85, ao));
    if (part == 6 || part == 8) return c * mix(shade, float3(1.0), 0.15) + 0.05 * edge;
    if (part == 1) {
        float glow = smoothstep(0.55, 1.0, dot(n, float3(-0.30, -0.55, 0.78)));
        // Deep in the opening and under the rim no light comes back.
        return (c * 0.95 * mix(shade, float3(0.97), 0.28) + 0.05 * glow + 0.05 * (1.0 - facing) * (1.0 - facing)) * mix(0.42, 1.0, smoothstep(0.0, 0.42, ao));
    }
    float3 r = float3(2.0 * facing * n.xy, 2.0 * facing * n.z - 1.0);
    // Polished metal is as bright as what it mirrors, satin metal only hints at it.
    if (part == 3) return c * (satin ? mix(0.80, 1.16, smoothstep(0.2, 3.0, room(r, 16.0))) : mix(0.42, 1.45, smoothstep(0.25, 2.2, room(r, 5.0)))) * mix(0.55, 1.0, smoothstep(0.0, 0.7, ao));
    float lamps = smoothstep(0.9, 3.6, room(r, 9.0)) * mix(0.45, 0.9, edge) * smoothstep(0.2, 0.8, ao);
    return mix(c * 0.97 * shade, float3(1.0), clamp(lamps * gloss, 0.0, 1.0));
}

// ---- Drawn: at rest on the page, calm surfaces without any sheen. Where parts meet there is a clear shadow, so that they stay apart ----

static float3 drawn(float3 c, float3 n, float ao, int part, float low) {
    if (part == 5) {
        float3 cool = float3(0.93, 0.95, 1.0);
        float3 d = mix(c * 1.02, c * 0.88 * cool, smoothstep(-1.1, 1.15, low));
        d = mix(d, c * 0.68 * cool, 1.0 - smoothstep(0.15, 0.62, ao));
        float rim = (1.0 - smoothstep(0.20, 0.34, n.z)) * smoothstep(0.4, 0.8, ao);
        return mix(d, mix(c, float3(1.0), 0.45), rim * 0.65);
    }
    if (part == 7) return c * mix(float3(0.86, 0.87, 0.895), float3(1.0), litside(n) * smoothstep(0.05, 0.60, ao));
    if (part < 2) {
        // White plastic and silicone, as calm as the ear cups: evenly a little darker towards the bottom, whatever the shape, as in a
        // symbol. Only surfaces far from the light and the places where parts meet stand out.
        float3 tone = mix(float3(1.0), float3(0.90, 0.91, 0.935), smoothstep(-1.0, 1.15, low)) * mix(float3(0.93, 0.94, 0.965), float3(1.0), smoothstep(0.05, 0.38, litside(n)));
        tone *= mix(float3(0.64, 0.66, 0.71), float3(1.0), smoothstep(0.10, 0.85, ao));
        return c * (part == 1 ? tone * float3(0.93, 0.94, 0.965) : tone);
    }
    float dark = part == 6 || part == 8 ? 0.84 : 0.90;
    float3 tone = mix(float3(dark, dark + 0.015, dark + 0.045), float3(1.0), litside(n));
    tone *= mix(float3(0.74, 0.76, 0.81), float3(1.0), smoothstep(0.12, 0.62, ao));
    return c * tone;
}

fragment float4 modelFragment(ModelPixel in [[stage_in]], constant ModelLook &u [[buffer(1)]]) {
    int part = int(in.part);
    float3 base = u.color[part].xyz;
    if (u.mirror.w > 0.0) {
        // On thin edges a sliver of a triangle can face away although the surface there does not: no line inside the model.
        if (normalize(in.normal).z > 0.12) discard_fragment();
        // Dark colours get a lighter outline, else they would melt into a dark page.
        float bright = dot(base, float3(0.3, 0.6, 0.1));
        return float4(mix(mix(base, float3(1.0), 0.22), base * float3(0.72, 0.735, 0.77), smoothstep(0.30, 0.42, bright)), 1.0);
    }
    float3 n = normalize(in.normal), c = base;
    float gloss = u.color[part].w, low = 0.0;
    if (part < 2) low = dot(in.place * u.mirror.xyz, float3(u.turn[0].y, u.turn[1].y, u.turn[2].y)) / 90.0;
    if (part == 2 && in.across > 0.5) {
        // A fine grille, its dots counted from the front (1) or from above (2). Only once it is lifted.
        c *= 1.0 + u.light.x * (0.3 - 0.75 * knit((in.across > 1.5 ? in.place.xz : in.place.xy) / 1.25));
    } else if (part == 5) {
        float3 l = (in.place - float3(CUP.xy, 0.0)) * u.mirror.xyz;
        low = dot(l, float3(u.turn[0].y, u.turn[1].y, u.turn[2].y)) / 72.0;
    } else if (part == 6) {
        // Around the opening, in the cup's own tilted frame.
        float2 l = in.place.xy - CUP.xy;
        float a = atan2(dot(l, float2(-CUP.w, CUP.z)), in.place.z);
        float deep = 1.0 - smoothstep(22.0, 33.0, in.across);
        c = mix(c, u.opening.xyz, deep);
        c *= 1.0 - 0.17 * knit(float2(a * 92.0 / 6.2831853, in.across / 3.0)) * (1.0 - deep);
    } else if (part == 8) {
        c *= 1.0 - 0.15 * knit(float2(in.place.z, in.across) / 2.7);
    }
    float cloths = u.surface[part].x;
    float3 rest = u.light.x < 1.0 ? drawn(c, n, in.ao, part, low) : c, lit = c;
    if (u.light.x > 0.0) lit = cloths > 0.0 ? cloth(c, n, in.ao, cloths - 1.0) : part == 5 ? aluminium(c, n, in.ao, low) : solid(c, n, in.ao, part, gloss, abs(in.across - 1.0) < 0.5);
    return float4(mix(rest, lit, u.light.x), 1.0);
}
