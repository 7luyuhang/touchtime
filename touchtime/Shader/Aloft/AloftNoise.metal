//
//  AloftNoise.metal
//  touchtime
//
//  What the clouds are made of: balls of all sizes that grow into one another, as a
//  cloud's do. Then the waves of the sea, and what the wind does to it. It's worked out
//  once, and is the same again at each of its sides.
//

#include "Aloft.h"

using namespace aloft;

// A number for each corner of a cell, the same again after `many`
static float3 cornerOf(int3 cell, int many, uint seed) {
    uint3 at = uint3((cell % many + many) % many);
    return drawn(at + uint3(seed * 131u, seed * 37u, seed * 61u));
}

// Balls that touch, `many` from side to side: 1 in the middle of one, and down to 0 in
// the creases between them
static float balls(float3 p, int many, uint seed) {
    float3 at = p * float(many);
    int3 cell = int3(floor(at));
    float3 in = at - float3(cell);
    float least = 8.0;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                int3 next = int3(x, y, z);
                float3 off = float3(next) + cornerOf(cell + next, many, seed) - in;
                least = min(least, dot(off, off));
            }
        }
    }
    return saturate(1.0 - least);
}

// Smooth noise about 0, `many` bumps from side to side
static float swell(float3 p, int many, uint seed) {
    float3 at = p * float(many);
    int3 cell = int3(floor(at));
    float3 in = at - float3(cell);
    float3 f = in * in * in * (in * (in * 6.0 - 15.0) + 10.0);
    float sum = 0.0;
    for (int i = 0; i < 8; i++) {
        int3 corner = int3(i & 1, (i >> 1) & 1, (i >> 2) & 1);
        float3 lean = normalize(cornerOf(cell + corner, many, seed) - 0.5);
        float3 part = mix(1.0 - f, f, float3(corner));
        sum += part.x * part.y * part.z * dot(lean, in - float3(corner));
    }
    return sum;
}

// The shape of them: a swell, and then balls in three sizes
kernel void aloftShape(texture3d<float, access::write> shape [[texture(0)]], uint3 cell [[thread_position_in_grid]]) {
    float3 p = (float3(cell) + 0.5) / float(shape.get_width());
    float wide = swell(p, 3, 1) + 0.5 * swell(p, 6, 2) + 0.25 * swell(p, 12, 3) + 0.125 * swell(p, 24, 4);
    shape.write(float4(saturate(0.5 + 0.75 * wide), balls(p, 6, 5), balls(p, 12, 6), balls(p, 24, 7)), cell);
}

// What's on their edges: smaller balls yet
kernel void aloftFine(texture3d<float, access::write> fine [[texture(0)]], uint3 cell [[thread_position_in_grid]]) {
    float3 p = (float3(cell) + 0.5) / float(fine.get_width());
    fine.write(float4(balls(p, 4, 11), balls(p, 8, 12), balls(p, 16, 13), saturate(0.5 + 0.8 * (swell(p, 5, 14) + 0.5 * swell(p, 10, 15)))), cell);
}

// The waves of the sea, the same again at each of its sides: how steep it is there, to the side
// and away. Then the square of that: from far off there's only what's left of it on the whole
// to see, and it tells how rough it is there. And how much of it is white, where waves break
kernel void aloftWaves(texture2d<float, access::write> waves [[texture(0)]], uint2 cell [[thread_position_in_grid]]) {
    float2 at = (float2(cell) + 0.5) / float(waves.get_width());
    const int many = 160;
    float2 lean = float2(0.0);
    float high = 0.0, broad = 0.0;
    for (int i = 0; i < many; i++) {
        float3 own = drawn(uint3(i, 7, 91)), more = drawn(uint3(i, 13, 57));
        // They're of all lengths, each a whole number of times from side to side. Most of them go
        // with the wind, the long ones more so than the short
        float share = (float(i) + own.x) / float(many), often = 11.0 * pow(16.0, share);
        float turn = -0.46 + (0.34 + 0.62 * share) * (own.y + more.x + more.y - 1.5) * 1.6;
        float2 way = round(often * float2(sin(turn), cos(turn)));
        float phase = 2.0 * M_PI_F * (dot(way, at) + own.z);
        lean += normalize(way) * cos(phase);
        high += share < 0.75 ? sin(phase) : 0.0;
        broad += share < 0.30 ? sin(phase) : 0.0;
    }
    // That's 0.1 of it on the whole
    lean *= 0.1 * sqrt(2.0 / float(many));
    // They break where they pile up the highest, most of all on a long one
    float piled = high * sqrt(2.0 / (0.75 * float(many))) + 0.35 * broad * sqrt(2.0 / (0.30 * float(many)));
    waves.write(float4(lean, dot(lean, lean), smoothstep(1.75, 2.9, piled)), cell);
}

// Smooth noise about 0 in a few sizes, each half as wide as the one before
static float rolling(float2 p, int many, uint seed, int times) {
    float sum = 0.0, share = 1.0;
    for (int i = 0; i < times; i++) {
        sum += share * swell(float3(p, 0.37), many, seed + uint(i));
        share *= 0.5;
        many *= 2;
    }
    return sum;
}

// The same drawn out along y. It's of three that are slanted against one another: where the cells
// of one end all at once there'd be a seam
static float drawnOut(float2 p, float longer, int many, uint seed, int times) {
    return 0.6 * (rolling(float2(longer * p.x, p.y + 6.0 * p.x), many, seed, times)
                + rolling(float2((longer + 1.0) * p.x + 0.37, p.y - 5.0 * p.x + 0.29), many, seed + 20, times)
                + rolling(float2((longer - 1.0) * p.x + 0.71, p.y + 9.0 * p.x + 0.53), many, seed + 40, times));
}

// What the wind and the currents leave on the sea, the same again at each of its sides: how hard
// it blows in gusts, and in rows along the wind. Then where there are slicks, which currents draw
// out into long lines, and how green it is
kernel void aloftWind(texture2d<float, access::write> wind [[texture(0)]], uint2 cell [[thread_position_in_grid]]) {
    float2 p = (float2(cell) + 0.5) / float(wind.get_width());
    // Eddies bend all of it, some of it more than the rest
    float2 bend = float2(rolling(p, 2, 101, 3), rolling(p + 0.31, 2, 111, 3));
    float2 q = p + 0.10 * bend, r = p + 0.05 * bend, s = p + 0.14 * bend;
    // Across the wind and along it, in whole numbers for it to be the same again
    const float2x2 blown = float2x2(2.0, -1.0, 1.0, 2.0);
    float2 torn = q + 0.08 * float2(rolling(q, 5, 201, 3), rolling(q + 0.43, 5, 211, 3));
    float gusts = rolling(torn, 4, 121, 5) + 0.35 * drawnOut(blown * q, 3.0, 2, 221, 3);
    float rows = drawnOut(blown * r, 12.0, 3, 131, 2);
    float slick = smoothstep(0.26, 0.60, drawnOut(blown * s, 22.0, 1, 161, 2) + 0.35 * gusts);
    float green = rolling(q + 0.71, 2, 191, 4);
    wind.write(saturate(float4(0.5 + 0.9 * gusts, 0.5 + 0.9 * rows, slick, 0.5 + 1.1 * green)), cell);
}

// How the clouds lie: how high they go there on the whole, a sea of them in long low swells.
// Then how closed that is: there are lanes in it that show what's under them, and some
// stretches are more open than others
kernel void aloftLie(texture2d<float, access::write> lie [[texture(0)]], texture3d<float> shape [[texture(1)]], uint2 cell [[thread_position_in_grid]]) {
    float2 at = (float2(cell) + 0.5) / float(lie.get_width());
    float4 broad = shape.sample(tiles, float3(at.x, 0.37, at.y), level(0.0));
    // The lanes are longer away from the lens than across
    float4 flock = shape.sample(tiles, float3(2.0 * at.y, 0.71, 6.0 * at.x), level(0.0));
    lie.write(float4(0.42 + 0.50 * (broad.r - 0.5), 0.46 * (flock.g - 0.66) + 0.62 * (flock.r - 0.5) + 0.50 * (broad.g - 0.66), 0.0, 0.0), cell);
}
