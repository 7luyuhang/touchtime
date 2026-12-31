//
//  PhotoFlow.metal
//  touchtime
//
//  A blurred photo whose colours flow slowly around each other, as if they
//  were afloat. Used as a SwiftUI layerEffect on the photo.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;

// `size`      the photo's, in points.
// `time`      seconds, for the flow.
// `strength`  how far it carries the colours, from 0, where they're where they
//             are in the photo, to 1: up to a quarter of the photo's width.
[[ stitchable ]]
half4 photoFlow(float2 position,
                SwiftUI::Layer layer,
                float2 size,
                float time,
                float strength)
{
    // From the photo's middle, in widths of it
    float2 p = (position - 0.5 * size) / size.x;

    // Waves, each of which slides the photo along its crests, one way at a
    // crest and the other in the trough next to it. That shears the photo and
    // squeezes no part of it, so its colours keep the share of it they have,
    // and on the whole it gets no lighter or darker, however the waves add up.
    // Each runs well across the one before, smaller, shorter and faster.
    float reach = 0.097 * strength; // in widths
    float frequency = 8.3;          // radians in a width
    float pace = 0.2;               // radians in a second
    for (int i = 0; i < 4; i++) {
        float turn = 2.8 + 2.4 * i;
        float2 along = float2(cos(turn), sin(turn));
        float2 across = float2(-along.y, along.x);
        p += along * reach * sin(frequency * dot(p, across) + pace * time + 1.9 * i);
        reach *= 0.75;
        frequency *= 1.3;
        pace *= 1.17;
    }

    // Past the photo's edges its outermost colours go on. They're read from
    // just inside of it, where there's nothing of what's around it in them.
    return layer.sample(clamp(p * size.x + 0.5 * size, 0.5, size - 0.5));
}
