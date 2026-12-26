//
//  HorizontalEdgeFade.metal
//  touchtime
//
//  Fades a view out toward the left and right edges of a container it
//  slides in, as a mask over the container would. Used as a SwiftUI
//  colorEffect on the views themselves, which keeps their blend modes
//  reaching what's behind the container.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;

// `leadingEdge`   the container's left edge, in the view's points.
// `trailingEdge`  the container's right edge, in the view's points.
// `width`         how far in from either edge the fade reaches.
[[ stitchable ]]
half4 horizontalEdgeFade(float2 position,
                         half4 color,
                         float leadingEdge,
                         float trailingEdge,
                         float width)
{
    float distance = min(position.x - leadingEdge, trailingEdge - position.x);
    // Smoothstep: a linear ramp shows hard bands where the fade starts and ends
    return color * half(smoothstep(0.0, width, distance));
}
