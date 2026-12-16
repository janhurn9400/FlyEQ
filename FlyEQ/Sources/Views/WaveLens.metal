#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The setup intro's liquid glass (WaveIntro.swift): bends what lies below a wave surface. `h` holds the surface
// heights above the bottom edge, spread across the width with 8 pt overhang on each side. Close under the surface the
// glass refracts along the surface's slope and lifts the image a little; while the water moves, the colour channels
// split slightly (chromatic aberration).
[[ stitchable ]] half4 waveLens(float2 pos, SwiftUI::Layer layer, float2 size, device const float *h, int count,
                                float strength, float aberration) {
    float fx = clamp((pos.x + 8.0) / (size.x + 16.0), 0.0, 1.0) * float(count - 1);
    int i = min(int(fx), count - 2);
    float hh = mix(h[i], h[i + 1], fx - float(i));
    float depth = pos.y - (size.y - hh);                               // > 0 under the surface
    if (depth < 0.0) return layer.sample(pos);
    float slope = (h[i + 1] - h[i]) / max((size.x + 16.0) / float(count - 1), 1.0);
    // Zero right at the surface, strongest a little below it, fading with depth: the image bends continuously
    // into the water instead of jumping at the waterline (a jump shows the same text twice, offset).
    float u = depth / 26.0;
    float rim = u * exp(1.0 - u);
    float2 off = float2(slope * 30.0 * rim, -rim * 8.0 * strength - depth * 0.02);
    // Dispersion along the surface normal: red and blue land a few points apart right under the surface, so
    // anything crossing the waterline (the title, the glow's edge) gets colour fringes.
    float2 n = normalize(float2(-slope, -1.0));
    // A fringe of a point or two, not whole shifted copies of the colour channels.
    float2 disp = n * aberration * 10.0 * rim;
    half4 r = layer.sample(pos + off + disp);
    half4 g = layer.sample(pos + off);
    half4 b = layer.sample(pos + off - disp);
    return half4(r.r, g.g, b.b, max(max(r.a, g.a), b.a));
}
