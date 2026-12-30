#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Where the photographs' far sea and open near water start, as shares of the height. Every plate shares them.
constant float horizon = 0.531;
constant float shore = 0.606;

static float wave(float x, float t) {
    return sin(x * 0.013 + t * 0.55) + 0.55 * sin(x * 0.029 - t * 0.8 + 1.7) + 0.25 * sin(x * 0.071 + t * 1.3 + 0.4);
}

/// Brings a photograph of the island to life: its own sea ripples and rises to `surface`, and the palms move in the wind.
/// `alone` leaves out everything but the water. All in points.
[[ stitchable ]] half4 water(float2 p, SwiftUI::Layer photo, float2 size, float time, float surface, float swell, float alone) {
    float edge = surface + wave(p.x, time) * 1.5 * swell;
    float depth = p.y - edge;

    float2 at = p;
    float2 share = p / size;
    float up = smoothstep(0.53, 0.30, share.y) * smoothstep(0.16, 0.26, share.x) * smoothstep(0.78, 0.68, share.x);
    at.x += up * swell * (1.5 * sin(time * 0.9 + share.y * 5) + 0.7 * sin(time * 2.1 + share.x * 40 + share.y * 23));
    at.y += up * swell * 0.7 * sin(time * 1.7 + share.x * 47);
    float open = max(smoothstep(0.22, 0.15, share.x), smoothstep(0.79, 0.85, share.x)) * smoothstep(horizon, shore, share.y);
    at.x += open * swell * 1.5 * sin(p.y * 0.7 + time * 1.4);
    half4 dry = photo.sample(at) * half(1 - alone);
    if (depth < 0) { return dry; }

    // The water under the shore is squeezed to fill what is under the new surface, so the bottom of the picture never moves.
    float from = max(edge, shore * size.y);
    float along = depth / max(1.0, size.y - edge);
    float near = 0.25 + (p.y / size.y - horizon) * 3.4;
    float2 wet = float2(p.x, from + along * (size.y - from));
    wet += near * swell * float2(0.5 * sin(wet.y * 0.11 / near - time * 1.05), 1.1 * sin(p.x * 0.021 / near + wet.y * 0.06 / near + time * 1.2));
    // Two copies drift with the wind and fade into each other as each one starts over.
    float2 wind = float2(7, 1.6) * near * swell;
    float turn = time * 0.23, first = fract(turn), second = fract(turn + 0.5);
    float2 low = float2(1, shore * size.y), high = size - 1;
    half4 sea = mix(photo.sample(clamp(wet - wind * (first - 0.5), low, high)), photo.sample(clamp(wet - wind * (second - 0.5), low, high)), half(abs(first * 2 - 1)));
    if (alone > 0) { return half4(sea.rgb, 1) * half(smoothstep(0.0, 1.5, depth)); }

    // Shallow water shows what it covers. Over open sea it fades in, so no line gives the edge away.
    half land = smoothstep(0.10h, 0.30h, distance(dry.rgb, sea.rgb));
    half cover = mix(half(smoothstep(0.0, 26.0, depth)), half(0.5 + 0.5 * smoothstep(0.0, 20.0, depth)) * half(smoothstep(0.0, 1.5, depth)), land);
    half foam = land * half(exp(-depth * 0.5) * smoothstep(0.0, 1.0, depth)) * half(0.6 + 0.4 * sin(p.x * 0.21 + time * 0.9) * sin(p.x * 0.083 - time * 0.6));
    half3 color = mix(dry.rgb, sea.rgb, cover);
    return half4(mix(color, max(color, dry.rgb * 0.4h + 0.55h * dot(sea.rgb, half3(0.6h)) + 0.25h), foam * 0.8h), 1);
}
