//
//  Aloft.h
//  touchtime
//
//  What the shaders of the world above the clouds have in common.
//
//  Places in it are in kilometers: to the right, up from the flat undersides of the
//  clouds, and away. It's the lens that goes by over them, and over the sea. The light is
//  linear until it's put on the screen.
//

#ifndef ALOFT_H
#define ALOFT_H

#include <metal_stdlib>
using namespace metal;

// All of a picture
struct AloftScreen {
    float4 position [[position]];
    // From the top left at 0 to the bottom right at 1
    float2 at;
};

namespace aloft {

// A gust that drives the clouds apart: AloftGust.swift has its twin
struct Gust {
    // Where it came down, to the side and away, and how large the pieces are that they break into.
    // Then which ones those are: they're others for each gust
    float4 place;
    // How far it has got, as 1 over the square of that, and how much of it is cleared. Then the same
    // for the picture before this one
    float4 reach;
    // How high the pieces are thrown, and how torn they are, and the same for the picture before
    float4 force;
};

// What's the same for the whole picture: AloftPainter.swift has its twin
struct Scene {
    // How far there's something to see to the side and up, as a share of how far away it
    // is. Then the same for the picture before this one
    float4 frame;
    // Where the lens is, and how far the clouds have grown into others
    float4 lens;
    // How far it has come since the picture before, and for how many rays that one still counts
    // at the most
    float4 moved;
    // How far from the middle of its pixel each ray goes. Then how far into its first step it
    // begins, and how much of a pixel there is to a kilometer that's one away
    float4 turn;
    // How far around the lens there are clouds, how thick the mist is that it's in, how
    // much of the sky is this one's own, and how much of the clouds is gaps
    float4 bank;
    // Where the lens gets through them, to the side and away, how far around that there's
    // sure to be a cloud, and how closed that is
    float4 gate;
    // Where the light comes from, and how much of it is night
    float4 toSun;
    // That light, and how much the sky glows around it
    float4 sun;
    // What comes from the sky high up, and how much the sun gleams in the sea. Then what comes
    // from low over the horizon
    float4 zenith;
    float4 horizon;
    // The colors of the sky from its top to the horizon, as the roots of how much light they
    // are: by those one goes evenly into the next
    float4 sky[5];
    // How far the stars have turned, and how bright they are. Then between where on the
    // screen there can be clouds, from the top at 0 to the bottom at 1
    float4 stars;
    // How far the long waves of the sea have come, and the short ones
    float4 waves;
    // How far what's nearest is out of focus, in points, and how much of its light is lost. Then
    // how high the picture is next to the screen, and how far down from the horizon that begins
    float4 near;
    // What the picture of what the gusts do shows: from how far to the side on, and how much of that,
    // both as shares of how far away it is. Then from how far away on, and up to how many times that,
    // both as powers of 2. It's all 0 while there are none
    float4 blown;
};

constexpr sampler smooth(filter::linear, address::clamp_to_edge);
constexpr sampler tiles(filter::linear, mip_filter::linear, address::repeat);
// There's nothing past the edges
constexpr sampler bounded(filter::linear, address::clamp_to_zero);

// How far around the earth is, twice over: what's far away is lower by its distance
// squared over that
constant float globe = 12742.0;

// How far it is until the lie of the clouds is the same again, to the side and away. All that
// the clouds and the sea are made of fits into 2080 kilometers a whole number of times, either
// way: AloftPainter.swift has the lens start over there
constant float2 stretch = float2(52.0, 32.0);

// Between how high up there are clouds, and how high the sea is that's under them. It's as far
// down as it is under small ones that come in flocks: they're at 2 to 7 kilometers
constant float lowest = -0.12, highest = 1.0, sea = -4.0;

// Another for each pixel, so that a few tries make a smooth blur
inline float scatter(float2 pixel) {
    return fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715))));
}

inline uint3 shuffled(uint3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

// Three numbers in [0, 1) for each cell
inline float3 drawn(uint3 cell) {
    return float3(shuffled(cell) >> 8u) / 16777216.0;
}

// How far the horizon is under the height of the eye: the earth is round
inline float dipAt(constant Scene &scene) {
    return sqrt(4.0 * max(scene.lens.y - 0.5, 0.0) / globe);
}

// How far it is that way until it's down at `low`, on a round earth. Under 0 if it never is
inline float downTo(float low, float3 lens, float3 way) {
    float part = way.y * way.y - 4.0 * (lens.y - low) / globe;
    return way.y < 0.0 && part > 0.0 ? 2.0 * (lens.y - low) / (sqrt(part) - way.y) : -1.0;
}

// The sky up there, looked at that way. There's less air over it than there is down at the
// water: what's pale is pressed down on the horizon, and it's darker over that
inline float3 skyAt(constant Scene &scene, float3 way) {
    // It's the same all along the horizon, also where that's far to the side. It sets out from
    // there slowly: what's under it is haze of one color, and there'd be an edge between them
    float dip = dipAt(scene), up = saturate((way.y / length(way.yz) + dip) / (0.62 + dip));
    up *= up / (up + 0.07 * (1.0 - up));
    // It's a single curve past all of the colors. Coming to rest at each, it'd be in bands
    float day = smoothstep(0.35, 0.75, scene.sun.b / max(scene.sun.r, 1e-4));
    float low = 4.0 * pow(saturate(1.0 - up), mix(2.5, 3.4, day));
    int index = min(int(low), 3);
    float f = low - float(index), g = 1.0 - f;
    float3 color = (g * g * g * scene.sky[max(index - 1, 0)].rgb + (4.0 - 3.0 * f * f * (2.0 - f)) * scene.sky[index].rgb
                  + (4.0 - 3.0 * g * g * (2.0 - g)) * scene.sky[index + 1].rgb + f * f * f * scene.sky[min(index + 2, 4)].rgb) / 6.0;
    color *= color * mix(1.0, mix(0.27, 0.75, scene.toSun.w), smoothstep(0.0, 0.9, up));
    // What makes it pale by day is further down, too: it's all the bluer
    color *= mix(float3(1.0), float3(0.74, 0.96, 1.16), day);
    // The sun's side of it, where that's low
    float near = saturate(dot(way, scene.toSun.xyz));
    color += scene.sun.rgb * scene.sun.w * (1.0 - 0.8 * day) * (0.05 * pow(near, 5.0) + 0.16 * pow(near, 34.0)) * exp(-5.5 * up);
    // Right over the clouds it's bright with what they send back. By day the blue of that gets
    // the furthest up and the red the least: what's white turns blue without going gray first
    float3 sun = mix(float3(dot(scene.sun.rgb, float3(0.25, 0.60, 0.15))), scene.sun.rgb, 0.78);
    float3 sent = mix(float3(0.46), float3(0.30, 0.36, 0.40), day) * sun + mix(0.7, 1.6, day) * scene.zenith.rgb + 0.30 * scene.horizon.rgb;
    return mix(color, sent, 0.86 * exp(-mix(float3(17.0), float3(20.0, 16.5, 10.5), day) * up));
}

// The light in the air between the lens and what's seen that way
inline float3 airAt(constant Scene &scene, float3 way) {
    float dip = dipAt(scene), down = -way.y - dip;
    float3 air = skyAt(scene, normalize(float3(way.x, max(way.y, -dip), way.z)));
    // Down toward the water there's only the sky's light in it
    return mix(air, float3(0.70, 1.15, 1.35) * scene.zenith.rgb + 0.04 * scene.horizon.rgb, 0.95 * smoothstep(0.0, 0.28, down));
}

// How much gets through it from that far away and that high up. The haze lies low over the sea:
// that's lost in it much sooner than the clouds are, which are over most of it
inline float3 clearAt(constant Scene &scene, float height, float away) {
    const float low = 2.5;
    float part = max(scene.lens.y - height, 0.02);
    float thick = low * exp((sea - height) / low) * (1.0 - exp(-part / low)) / part;
    return exp(-float3(1.0 / 12.0, 1.0 / 11.0, 1.0 / 9.6) * thick * away);
}

// Where a place is in the picture of what the gusts do, and the other way around. That shows the
// clouds from above, and the coarser the further away they are
inline float2 blownTo(constant Scene &scene, float2 place) {
    float2 off = place - scene.lens.xz;
    return off.y > 0.0 ? (float2(off.x / off.y, log2(off.y)) - scene.blown.xz) / scene.blown.yw : float2(-1.0);
}

inline float2 blownAt(constant Scene &scene, float2 at) {
    at = scene.blown.xz + at * scene.blown.yw;
    return scene.lens.xz + exp2(at.y) * float2(at.x, 1.0);
}

// Which way it's seen at `at`, which goes from the top left at 0 to the bottom right at 1
inline float3 wayAt(float2 frame, float2 at) {
    return float3(float2(2.0 * at.x - 1.0, 1.0 - 2.0 * at.y) * frame, 1.0);
}

// How near it is, from the horizon at 0 to the lower edge of the screen at 1
inline float nearAt(constant Scene &scene, float2 at) {
    return saturate((2.0 * at.y - 1.0) * scene.near.z);
}

// How far it's out of focus there, in points
inline float spreadAt(constant Scene &scene, float2 at) {
    return scene.near.x * smoothstep(scene.near.w, 1.0, nearAt(scene, at));
}

// One picture drawn larger, smoothly
inline float4 enlarged(texture2d<float> picture, float2 at) {
    float2 size = float2(picture.get_width(), picture.get_height());
    float2 spot = at * size, middle = floor(spot - 0.5) + 0.5, f = spot - middle;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    float2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    float2 w3 = f * f * (-0.5 + 0.5 * f);
    float2 w12 = w1 + w2, at12 = (middle + w2 / w12) / size, at0 = (middle - 1.0) / size, at3 = (middle + 2.0) / size;
    float4 sum = picture.sample(smooth, float2(at12.x, at12.y)) * w12.x * w12.y
               + picture.sample(smooth, float2(at0.x, at12.y)) * w0.x * w12.y + picture.sample(smooth, float2(at3.x, at12.y)) * w3.x * w12.y
               + picture.sample(smooth, float2(at12.x, at0.y)) * w12.x * w0.y + picture.sample(smooth, float2(at12.x, at3.y)) * w12.x * w3.y;
    float weights = w12.x * w12.y + (w0.x + w3.x) * w12.y + w12.x * (w0.y + w3.y);
    return max(sum / weights, 0.0);
}

} // namespace aloft

#endif
