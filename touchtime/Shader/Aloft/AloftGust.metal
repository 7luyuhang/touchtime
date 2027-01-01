//
//  AloftGust.metal
//  touchtime
//
//  What a gust does to the clouds: they break into pieces, and those fly apart. Each keeps
//  its shape on the way, or they'd be drawn out into a ring.
//
//  It's all in a small picture of them from above, made before they are: where what's at a
//  place now has come from. It only shows where there are gusts, to be fine enough there. So
//  it's one look at that for a step of a ray, however many there are, and no work at all when
//  there are none.
//

#include "Aloft.h"

using namespace aloft;

// How much further a gust gets away from the lens than to the side: that's seen at a slant
constant float longer = 1.3;

// How far it is from the middle of a gust, squared
static float farIn(float2 off) {
    return off.x * off.x + off.y * off.y / (longer * longer);
}

// The middle of a gust is cleared, and all of what was in it is driven out, closer and closer
// together up to where the gust ends. What was at `y` is at y + cleared * (1 - y) * (1 - y) now, both
// as shares of how far that is, squared. This is the way back
static float cameFrom(float x, float cleared) {
    float all = 1.0 - 4.0 * cleared * (1.0 - x);
    return x > cleared ? 2.0 * (x - cleared) / (1.0 - 2.0 * cleared + sqrt(max(all, 0.0))) : 0.0;
}

static float2 turned(float2 off, float by) {
    return float2(off.x * cos(by) - off.y * sin(by), off.x * sin(by) + off.y * cos(by));
}

// One of the pieces, from the middle of the gust
struct Piece {
    // Where its middle was, and three numbers of its own
    float2 rest;
    float3 luck;
};

static Piece pieceOf(constant Gust &gust, int2 cell) {
    float3 luck = drawn(uint3(uint2(cell + 512), uint(gust.place.w)));
    return {(float2(cell) + 0.8 * (luck.xy - 0.5)) * gust.place.z, luck};
}

// Where its middle is now, how high up, and how far it has turned
struct Flight {
    float2 at;
    float lift, turn;
};

static Flight flightOf(Piece piece, float2 reach, float lift) {
    float y = farIn(piece.rest) * reach.x;
    // The gust hasn't got there yet
    if (y >= 1.0) return {piece.rest, 0.0, 0.0};
    // No two of them fly alike: one gets further than the next, or higher, and turns the other way
    float in = 1.0 - y, out = sqrt(1.0 + reach.y * in * in / max(y, 1e-6)) - 1.0;
    float high = 0.4 + 1.2 * fract(7.0 * piece.luck.z), round = fract(13.0 * piece.luck.z) - 0.5;
    return {piece.rest * (1.0 + (0.75 + 0.5 * piece.luck.z) * out), 4.0 * y * in * high * lift, 2.8 * round * in * reach.y};
}

// How torn a piece is: there's little left of what was in the middle of the gust, and of where it
// broke off the others, by `edge`. That only grows together again once it's back there
static float tornAt(constant Gust &gust, Piece piece, Flight flight, float reach, float edge, float torn) {
    float middle = 1.0 - smoothstep(0.05, 0.25, sqrt(farIn(piece.rest) * reach));
    return 0.9 * torn * middle + edge * saturate(length(flight.at - piece.rest) / (0.3 * gust.place.z));
}

struct Blown {
    // How far it is from here to where what's here has come from, and how torn that is
    float4 from [[color(0)]];
    // How far it has come since the picture before, and how much it has been torn
    float4 since [[color(1)]];
};

fragment Blown aloftBlown(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]], constant Gust *gusts [[buffer(1)]],
                          constant int &count [[buffer(2)]], texture3d<float> shape [[texture(0)]]) {
    float2 here = blownAt(scene, in.at), at = here;
    Blown blown = {float4(0.0), float4(0.0)};
    // The last of them came upon what those before had left
    for (int i = count - 1; i >= 0; i--) {
        constant Gust &gust = gusts[i];
        float2 off = at - gust.place.xy;
        float x = farIn(off) * gust.reach.x, size = gust.place.z;
        if (x >= 1.5) continue;
        // About where it has come from, and how little that has been drawn out: from 1 at rest to 0 in the
        // middle. They don't break along straight lines, but where those are drawn out, too, there'd only
        // be crumbs. So they're the straighter there
        float y = cameFrom(x, gust.reach.y), back = sqrt(y / max(x, 1e-6)), even = back * (1.0 - 2.0 * gust.reach.y * (1.0 - y));
        float2 was = off * back, part = was / (3.0 * size);
        float2 bend = size * min(1.6 * even, 1.0) * (shape.sample(tiles, float3(part.x, 0.31, part.y), level(2.5)).gr - float2(0.66, 0.50));
        // It's part of the piece that's the closest, which is one of those that were around there
        int2 about = int2(floor(was / size)), cell = about;
        Piece piece = {off, float3(0.0)};
        Flight now = {off, 0.0, 0.0};
        float near = 1e6, next = 1e6;
        for (int j = 0; j < 16; j++) {
            int2 one = about + int2(j % 4, j / 4) - 1;
            Piece other = pieceOf(gust, one);
            Flight flight = flightOf(other, gust.reach.xy, gust.force.x);
            float away = length(off + bend - flight.at);
            next = min(next, max(away, near));
            if (away < near) {
                near = away;
                cell = one;
                piece = other;
                now = flight;
            }
        }
        if (farIn(piece.rest) * gust.reach.x >= 1.0) continue;
        // How close it is to where that broke off the others, or to where it's up against one now
        float2 bent = piece.rest + turned(off + bend - now.at, -now.turn);
        for (int j = 0; j < 9; j++) {
            if (j != 4) next = min(next, length(bent - pieceOf(gust, cell + int2(j % 3, j / 3) - 1).rest));
        }
        Flight before = flightOf(piece, gust.reach.zw, gust.force.z);
        float edge = 1.0 - smoothstep(0.0, 0.5 * size, next - near);
        // There's less and less of it toward there, and nothing at all right where it broke
        edge = 0.9 * edge + 0.6 * smoothstep(0.7, 1.0, edge);
        float torn = tornAt(gust, piece, now, gust.reach.x, edge, gust.force.y);
        float2 in = off - now.at, then = before.at + turned(in, before.turn - now.turn);
        blown.since += float4(off.x - then.x, now.lift - before.lift, off.y - then.y, abs(torn - tornAt(gust, piece, before, gust.reach.z, edge, gust.force.w)));
        blown.from.yw += float2(-now.lift, torn);
        at = gust.place.xy + piece.rest + turned(in, -now.turn);
    }
    blown.from.xz = at - here;
    return blown;
}
