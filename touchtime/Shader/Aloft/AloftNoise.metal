//
//  AloftNoise.metal
//  touchtime
//
//  What the clouds are made of: balls of all sizes that grow into one another, as a
//  cloud's do. It's worked out once, and is the same again at each of its sides.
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
// and away. Then the squares of that: from far off there's only what's left of it on the whole
// to see, and they tell how rough it is there
kernel void aloftWaves(texture2d<float, access::write> waves [[texture(0)]], uint2 cell [[thread_position_in_grid]]) {
    float2 at = (float2(cell) + 0.5) / float(waves.get_width());
    const int many = 144;
    float2 lean = float2(0.0);
    for (int i = 0; i < many; i++) {
        float3 own = drawn(uint3(i, 7, 91)), more = drawn(uint3(i, 13, 57));
        // They're of all lengths, each a whole number of times from side to side. Most of them come
        // with the wind, the long ones more so than the short
        float share = (float(i) + own.x) / float(many), often = 13.0 * pow(12.0, share);
        float turn = 0.35 + (0.30 + 0.55 * share) * (own.y + more.x + more.y - 1.5) * 1.6;
        float2 way = round(often * float2(sin(turn), cos(turn)));
        lean += normalize(way) * cos(2.0 * M_PI_F * (dot(way, at) + own.z));
    }
    // That's 0.1 of it on the whole
    lean *= 0.1 * sqrt(2.0 / float(many));
    waves.write(float4(lean, lean * lean), cell);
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
