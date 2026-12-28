//
//  WaterSurface.metal
//  touchtime
//
//  Calm water seen from a little above it, drawn in place of a view and
//  mirroring that view. The horizon is the view's top edge, and the view is
//  taken to stand upright on it, out of sight: what it shows along its
//  bottom edge comes back right below the horizon, and what it shows higher
//  up comes back nearer the eye.
//
//  Places on the water are in camera heights, across and away from the eye.
//  Each pixel looks at one spot, finds how the waves and the ripples tilt
//  the water there, and takes the sky from where that mirrors it. Waves too
//  short to show in a pixel roughen it instead, which draws out what it
//  mirrors toward the eye: over far water, lights turn into columns.
//

#include <SwiftUI/SwiftUI_Metal.h>
#include <metal_stdlib>
using namespace metal;

namespace water {

// How many numbers there are for each wave and for each ripple
constant int waveStride = 6;
constant int rippleStride = 5;
// The waves tall enough to hide water behind them, the longest ones, which
// come first
constant int swellCount = 5;
// How much of the light that gets into the water comes back out of it
constant float3 bodyTint = float3(0.05, 0.12, 0.15);
// The color of a night sky's own light
constant float3 starColor = float3(0.35, 0.52, 1.0);

float3 toLinear(float3 color) {
    return pow(max(color, 0.0), 2.2);
}

float3 toDisplay(float3 color) {
    return pow(max(color, 0.0), 1.0 / 2.2);
}

float hash(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// Smooth noise in [0, 1], about one bump to a unit
float noise(float2 p) {
    float2 cell = floor(p);
    float2 f = p - cell;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(cell), hash(cell + float2(1.0, 0.0)), f.x),
               mix(hash(cell + float2(0.0, 1.0)), hash(cell + float2(1.0, 1.0)), f.x), f.y);
}

// How ruffled the wind leaves the water at `spot`, as a share of the usual:
// next to nothing on a slick, about twice as much under a gust. The patches
// drift toward the eye with the wind.
float gust(float2 spot, float elapsed) {
    float2 drift = float2(0.05, 0.16) * elapsed;
    float wide = noise(spot * float2(0.22, 0.34) + 0.3 * drift + 40.0);
    float narrow = noise(spot * float2(0.75, 1.15) + 1.1 * drift + 11.0);
    // Far off the narrow ones would be less than a pixel across
    narrow = mix(narrow, 0.5, smoothstep(6.0, 16.0, spot.y));
    return mix(0.12, 1.9, smoothstep(0.28, 0.72, 0.62 * wide + 0.38 * narrow));
}

// What a picture of something has at `at`, in half widths of that from the
// middle of it, right and down. `bounds` is what the picture takes up around
// there, left, top, right and bottom. It's the part of `pictures` that starts at
// `part.x` and is `part.y` wide, in shares of their width.
float4 look(float2 at, float4 bounds, texture2d<half> pictures, float2 part) {
    constexpr sampler smooth(filter::linear, address::clamp_to_zero);
    float2 share = (at - bounds.xy) / (bounds.zw - bounds.xy);
    // Or it would go on into the one beside it
    if (share.x < 0.0 || share.x > 1.0) return float4(0.0);
    return float4(pictures.sample(smooth, float2(part.x + part.y * share.x, share.y)));
}

// What `ray` meets of what floats on its way up from the water at `spot`,
// `lift` above level water. That's taken for a picture of itself, as it looks
// from the water, that stands upright across its middle. `item` is where it is,
// across and away, half its width, and how high it floats. `bounds`, `pictures`
// and `part` are as `look` has them, `lean` is how far its right side is down,
// and `depth` how far its far side goes on over the water behind its middle, in
// half widths of it. Half its width to the right of that, it's brighter by
// `slant` than it is in the picture, and to the left darker.
float4 itemAlong(float3 ray, float2 spot, float lift, float4 item, float4 bounds, float lean, float depth, float slant, texture2d<half> pictures, float2 part) {
    // Its far side is still over the water right behind its middle, but from
    // further off, rays only lead away from it
    if (spot.y > item.y + depth * item.z) return float4(0.0);
    float reach = (item.y - spot.y) / max(ray.z, 1e-3);
    float2 at = (float2(spot.x, lift) + reach * ray.xy - item.xw) / item.z;
    at = float2(cos(lean) * at.x - sin(lean) * at.y, sin(lean) * at.x + cos(lean) * at.y);
    float4 seen = look(float2(at.x, -at.y), bounds, pictures, part);
    return float4(seen.rgb * (1.0 + slant * at.x), seen.a);
}

} // namespace water

// `size` is the size of the view, and `pane` that of the part of it on the
// screen, in the middle under the horizon. The sky it shows is as high as the
// pane, and stands at its bottom: as see-through as that is, white light
// shines in it. Only `shown` of the water is drawn, in the middle under the
// horizon too. `focal` is the camera's focal length and
// `pixel` the size of a pixel, both in points. `eye` is how high the camera is
// by now, in camera heights: it can leave the water. `zenith` and `horizon` are
// the colors of the sky the view shows, at its top and at its bottom, and
// `starlight` how bright the sky is higher up than the view shows, where only
// a dark night has anything to add. `item` floats on the water, as faint as
// `itemOpacity`, and `itemPicture` is what the water sees of it. It's mirrored
// `itemShine` times as bright as it would be, and brighter by `itemSlant` on its
// right than that, where there's a flame. Where it's faint, that's only the
// left half of the picture, and the right half is what it's in front of, which
// takes up `itemCover` around it.
[[ stitchable ]]
half4 waterSurface(float2 position,
                   SwiftUI::Layer layer,
                   float2 size,
                   float2 pane,
                   float2 shown,
                   float focal,
                   float eye,
                   float pixel,
                   float elapsed,
                   half4 zenith,
                   half4 horizon,
                   float starlight,
                   device const float *waves, int waveFloats,
                   device const float *ripples, int rippleFloats,
                   float rippleCount,
                   float4 item,
                   float4 itemBounds,
                   float4 itemCover,
                   float itemLean,
                   float itemDepth,
                   float itemShine,
                   float itemSlant,
                   float itemOpacity,
                   texture2d<half> itemPicture)
{
    // From the pixel to the spot of water it looks at
    float below = max(position.y, 0.5 * pixel);
    float across = position.x - 0.5 * size.x;
    if (abs(across) > 0.5 * shown.x || below > shown.y) return half4(horizon.rgb, 1.0h);
    float3 gaze = normalize(float3(across, -below, focal));
    float2 spot = float2(across, focal) * eye / below;
    // How much a pixel takes in: this much of the distance, either way
    float grain = pixel / below;

    // The swell lifts the water, and meets the gaze nearer than level water
    // would
    int waveCount = waveFloats / water::waveStride;
    float lift = 0.0;
    for (int i = 0; i < min(water::swellCount, waveCount); i++) {
        int at = i * water::waveStride;
        float2 turn = float2(waves[at], waves[at + 1]);
        float2 steepness = float2(waves[at + 2], waves[at + 3]);
        float phase = dot(turn, spot);
        float2 turned = float2(turn.x * eye, phase) * grain;
        lift += exp(-0.25 * dot(turned, turned)) * sin(phase - waves[at + 4]) * length(steepness) / length(turn);
    }
    spot *= 1.0 - lift / eye;

    // How the water slopes there, and how much its slopes vary within the
    // pixel
    float gust = water::gust(spot, elapsed);
    float2 slope = float2(0.0);
    float2 rough = float2(0.000012);
    for (int i = 0; i < waveCount; i++) {
        int at = i * water::waveStride;
        float2 turn = float2(waves[at], waves[at + 1]);
        float2 steepness = float2(waves[at + 2], waves[at + 3]) * mix(1.0, gust, waves[at + 5]);
        float phase = dot(turn, spot);
        // How far the wave turns across the pixel: the further, the less of
        // it is left to see
        float2 turned = float2(turn.x * eye, phase) * grain;
        float blur = dot(turned, turned);
        if (blur > 14.0) {
            rough += 0.5 * steepness * steepness;
            continue;
        }
        float seen = exp(-0.25 * blur);
        slope += seen * cos(phase - waves[at + 4]) * steepness;
        rough += (1.0 - seen * seen) * 0.5 * steepness * steepness;
    }

    // Ripples, as anything dropped into deep water sets off: long waves
    // outrun short ones, so a ring goes by as a train of waves that get
    // shorter and shorter
    for (int i = 0; i < int(rippleCount); i++) {
        int at = i * water::rippleStride;
        float2 away = spot - float2(ripples[at], ripples[at + 1]);
        float age = ripples[at + 2];
        float strength = ripples[at + 3];
        float reach = ripples[at + 4];
        float span = max(length(away), 1e-5);
        float ring = max(span / reach, 0.05);
        float phase = 0.25 * age * age / ring;
        float pitch = phase / ring;
        // Too short to last, or too long to see
        if (pitch > 5.0 || pitch < 0.04) continue;

        float2 heading = away / span;
        float steepness = strength * pitch * pitch * exp(-(0.35 + 0.0015 * age) * pitch * pitch)
            / pow(ring * ring + 2.0, 0.3);
        float2 turn = heading * (pitch / reach);
        float2 turned = float2(turn.x * eye, dot(turn, spot)) * grain;
        float seen = exp(-0.25 * dot(turned, turned));
        slope += seen * steepness * sin(phase) * heading;
        rough += (1.0 - seen * seen) * 0.5 * steepness * steepness * heading * heading;
    }
    // Water breaks before it gets any steeper than this
    slope /= sqrt(1.0 + dot(slope, slope) / 0.36);

    // What the faces of the water within the pixel mirror, each tilted a
    // little more toward the eye than the last. Which tilts those are differs
    // from pixel to pixel, so that a few make a smooth blur
    float3 body = water::bodyTint
        * mix(water::toLinear(float3(zenith.rgb)), water::toLinear(float3(horizon.rgb)), 0.3);
    float3 stars = starlight * water::starColor;
    float scatter = fract(52.9829189 * fract(dot(position / pixel, float2(0.06711056, 0.00583715))));
    float spread = sqrt(rough.y);
    // How near the eye, from the horizon at 0 to the pane's bottom edge at 1
    float near = saturate(position.y / pane.y);
    // How much of the light in the sky is mirrored there: the most toward the
    // horizon, down to none before the edge
    float lit = 1.5 * (1.0 - smoothstep(0.2, 0.9, near));
    // The sky in the view, and no further: not into the pixels on its edge,
    // which it may only fill in part
    float2 skyStart = float2(0.0, size.y - pane.y) + 2.0 * pixel;
    float2 skyEnd = size - 2.0 * pixel;

    // It's in front of some of its own mirror image. That isn't to show through
    // it where it's faint: together they're as faint as each is by itself.
    bool isFaint = itemOpacity < 1.0;
    float itemShown = itemOpacity;
    if (isFaint && itemOpacity > 0.0) {
        float row = focal / item.y;
        float2 middle = float2(0.5 * size.x + row * item.x, row * (eye - item.w));
        float hidden = water::look((position - middle) / (row * item.z), itemCover, itemPicture, float2(0.5, 0.5)).a;
        itemShown *= (1.0 - hidden) / (1.0 - itemOpacity * hidden);
    }

    float3 light = float3(0.0);
    // The same with what floats there in it
    float3 itemLight = float3(0.0);
    float total = 0.0;
    const int faceCount = 5;
    for (int i = 0; i < faceCount; i++) {
        float tilt = 5.6 * ((float(i) + scatter) / float(faceCount) - 0.5);
        float3 face = normalize(float3(-slope.x, 1.0, -(slope.y + tilt * spread)));
        float facing = dot(face, -gaze);
        // A face turned away from the eye is out of its sight
        float weight = exp(-0.5 * tilt * tilt) * max(facing, 0.002);

        // Water mirrors the more, the flatter it's looked across
        float edge = 1.0 - saturate(facing);
        float mirrored = 0.02 + 0.98 * edge * edge * edge * edge * edge;
        float3 ray = reflect(gaze, face);
        float2 toSky = ray.xy / max(ray.z, 1e-3);
        float2 at = float2(0.5 * size.x + focal * toSky.x, size.y - focal * max(toSky.y, 0.0));
        float4 seen = float4(layer.sample(clamp(at, skyStart, skyEnd)));
        float3 sky = water::toLinear(mix(seen.rgb / max(seen.a, 1e-3), 1.0, lit * (1.0 - seen.a)));
        // Light that comes up off other water rather than down from the sky
        sky *= mix(1.0, 0.4, smoothstep(0.0, 0.08, -toSky.y));
        float overhead = (toSky.y - 0.95) / 0.42;
        sky += exp(-overhead * overhead) * stars;

        float3 given = mix(body, sky, mirrored);
        light += weight * given;
        if (itemShown > 0.0) {
            float4 met = water::itemAlong(
                ray, spot, lift, item, itemBounds, itemLean, itemDepth, itemSlant, itemPicture, float2(0.0, isFaint ? 0.5 : 1.0)
            );
            float3 color = water::toLinear(met.rgb / max(met.a, 1e-3));
            given = mix(given, mix(body, color, min(itemShine * mirrored, 1.0)), met.a);
        }
        itemLight += weight * given;
        total += weight;
    }

    // Far water fades into the sky at the horizon, and near water into the
    // dark
    float clear = exp(-min(length(spot), 260.0) / 110.0);
    float3 far = water::toLinear(float3(horizon.rgb));
    // What floats fades in the colors on the screen. In linear light its mirror
    // image would stay much the brighter of the two.
    float3 color = mix(
        water::toDisplay(mix(far, light / total, clear)),
        water::toDisplay(mix(far, itemLight / total, clear)),
        itemShown
    );
    color *= 1.0 - 0.5 * near * smoothstep(0.55, 1.0, near);

    // Keeps the darkest gradients from banding
    color += (water::hash(position / pixel) - 0.5) / 255.0;
    return half4(half3(color), 1.0h);
}
