#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] float2 personaRipple(float2 position, float2 size, float time, float amplitude) {
    float2 center = size * 0.5;
    float2 delta = position - center;
    float dist = length(delta);
    float maxDist = length(center);
    float normDist = clamp(dist / max(maxDist, 0.0001), 0.0, 1.0);

    float edgeFade = 1.0 - smoothstep(0.82, 1.0, normDist);
    float wave = sin(normDist * 10.0 - time * 2.4);
    float2 dir = (dist > 0.0001) ? (delta / dist) : float2(0.0);

    float2 offset = dir * wave * amplitude * edgeFade;
    return position + offset;
}
