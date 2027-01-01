//
//  Aloft.metal
//  touchtime
//
//  The clouds, from below, from in them and from above: only where the lens is makes
//  the difference. Each ray goes through them in steps, and finds at each how much of
//  the sun and of the sky gets there. That's done for few pixels at a time, each time
//  for others in between, and comes together over a few pictures: over more of them far
//  off, where they hardly move.
//

#include "Aloft.h"

using namespace aloft;

// How thick they are: this much of the light is lost on a kilometer, as a power of e
constant float thickness = 46.0;

// How far in them a place is
struct Bulk {
    // In kilometers: over 0 in them, and under it out of them
    float in;
    // How far up it is next to what's around it, from 0 in a hollow to 1 on a height
    float open;
    // How far under their top it is
    float deep;
    // How much of them is left there, where they come to an end
    float left;
    // How far it is from being closed enough for any: over 0 in a lane
    float gap;
    // How torn a gust has left them there: over 0 around where they broke
    float torn;
};

// How high they go there, and how closed that is: see `aloftLie`. Then how close it is to
// where the lens goes through them, from 0 to 1
static float3 topAt(constant Scene &scene, texture2d<float> lie, float2 at) {
    // It's turned, for nobody to see when it's the same again
    float2 along = float2(0.8 * at.x - 0.6 * at.y, 0.6 * at.x + 0.8 * at.y);
    float2 top = lie.sample(tiles, along / stretch, level(0.0)).xy;
    // The lens doesn't get through them where there are none
    float near = 1.0 - smoothstep(0.3, 1.0, length(at - scene.gate.xy) / scene.gate.z);
    return float3(mix(top, max(top, float2(0.50, scene.gate.w + 0.6 * top.y)), near), near);
}

static Bulk bulkAt(constant Scene &scene, texture2d<float> lie, texture3d<float> shape, texture3d<float> fine, texture2d<float> blown, float3 place, float away, bool isFine) {
    float height = place.y + dot(place.xz - scene.lens.xz, place.xz - scene.lens.xz) / globe, torn = 0.0;
    if (scene.blown.y > 0.0) {
        // A gust has driven them here from somewhere else
        float4 from = blown.sample(bounded, blownTo(scene, place.xz), level(0.0));
        place += from.xyz;
        height += from.y;
        torn = from.w;
    }
    float3 top = topAt(scene, lie, place.xz);
    // What it has broken off is round, and there's nothing between that and the rest
    top.xy -= float2(0.3 * torn, torn * torn);
    // What's smaller than a pixel from there is left out
    float small = away * scene.turn.w;
    // They lie in rolls, across the way it's looked at and a little aslant
    float3 at = float3((12.0 * place.x - 5.0 * place.z) / 13.0, place.y, (5.0 * place.x + 12.0 * place.z) / 13.0);
    float4 ball = shape.sample(tiles, at / float3(6.4, 4.4, 4.0) + float3(0.0, scene.lens.w, 0.0), level(log2(max(small / 0.031, 1.0))));
    // They're piled up where the lens comes out of them
    float pile = scene.bank.z * top.z;
    float bumps = (0.34 + 0.20 * pile) * (ball.r - 0.5) + (0.13 + 0.34 * pile) * (ball.g - 0.66) + (0.070 + 0.10 * pile) * (ball.b - 0.66)
                + 0.036 * (ball.a - 0.66);
    Bulk bulk;
    bulk.deep = top.x + bumps - height;
    bulk.open = saturate(0.60 + (height - top.x + 0.02) / 0.34);
    // Toward a lane they're torn: thinner and thinner, from above and from below
    float close = top.y + 0.50 * (ball.r - 0.5) + 0.36 * (ball.g - 0.66) + 0.24 * (ball.b - 0.66) + 0.17 * (ball.a - 0.66);
    float full = smoothstep(scene.bank.w - 0.13, scene.bank.w + 0.15, close);
    // Right behind where they're torn there can be more of them
    bulk.gap = scene.bank.w - 0.13 - close - torn;
    bulk.torn = torn;
    // They get thin before they come to an end, but for where that's over the horizon
    float past = scene.bank.z > 0.5 ? 0.0 : length(place.xz - scene.lens.xz) / scene.bank.x;
    bulk.left = full * (1.0 - smoothstep(0.45, 0.85, past + 1.5 * (ball.r - 0.5) + 0.7 * (ball.g - 0.66) + 0.3 * (ball.b - 0.66)));
    float thin = 1.0 - bulk.left;
    bulk.in = bulk.deep - 0.17 * thin;
    // They're flat underneath, but for some rags
    bulk.in = min(bulk.in, 0.8 * (height + 0.10 * ball.b - 0.30 * thin * thin));
    if (isFine && bulk.in > -0.10) {
        float4 edge = fine.sample(tiles, at.zxy / float3(0.40, 0.64, 0.40), level(log2(max(small / 0.0066, 1.0))));
        bulk.in += 0.030 * (edge.a - 0.5) + 0.028 * (edge.r - 0.66) + 0.015 * (edge.g - 0.66) + 0.008 * (edge.b - 0.66)
                 + thin * (0.150 * (edge.a - 0.56) + 0.050 * (edge.r - 0.70) + 0.045 * (edge.g - 0.68) + 0.020 * (edge.b - 0.66));
    }
    return bulk;
}

// How thick it is there, from 0 to 1: they begin softly
static float fullAt(Bulk bulk, float away) {
    float in = saturate(bulk.in / max(0.052, 0.005 * away));
    return in * in * bulk.left;
}

// The same for a stretch of that length, by the one place in the middle of it
static float fullOver(Bulk bulk, float away, float stretch) {
    float soft = max(max(0.052, 0.005 * away), 0.55 * stretch);
    float in = saturate((bulk.in + 0.34 * max(soft - 0.06, 0.0)) / soft);
    return in * in * bulk.left;
}

// How much light is sent on by what's lit from that way: forward mostly, and some of it back
static float sentOn(float cosine, float forward) {
    float back = 0.28 * forward;
    float a = (1.0 - forward * forward) / pow(1.0 + forward * forward - 2.0 * forward * cosine, 1.5);
    float b = (1.0 - back * back) / pow(1.0 + back * back + 2.0 * back * cosine, 1.5);
    return mix(b, a, 0.5);
}

// What has been sent on so often that it comes from all over: it soaks through them, and
// there's less of it further down
static float3 soakedAt(constant Scene &scene, float deep) {
    float3 sun = mix(float3(dot(scene.sun.rgb, float3(0.25, 0.60, 0.15))), scene.sun.rgb, 0.45);
    return (0.36 * sun + 1.2 * scene.zenith.rgb + 0.5 * scene.horizon.rgb) / (1.0 + 2.4 * max(deep, 0.0));
}

// What a place in the clouds sends to the lens
static float3 litAt(constant Scene &scene, texture2d<float> lie, texture3d<float> shape, texture3d<float> fine, texture2d<float> blown, float3 place, float away, float cosine, Bulk bulk) {
    // What's in the sun's way, in longer and longer stretches
    const float far[6] = {0.012, 0.038, 0.088, 0.19, 0.43, 0.98};
    const float wide[6] = {0.024, 0.030, 0.070, 0.15, 0.32, 0.75};
    float passed = 0.0;
    for (int i = 0; i < 6; i++) {
        Bulk next = bulkAt(scene, lie, shape, fine, blown, place + scene.toSun.xyz * far[i], away, i < 2);
        passed += wide[i] * fullOver(next, away, wide[i]);
        if (passed * thickness > 40.0) break;
    }
    passed *= thickness;
    // It doesn't just go straight on: what's been sent on more than once gets further, and
    // comes from all over
    float sun = 0.0, left = 1.0, share = 1.0, forward = 0.76;
    for (int i = 0; i < 3; i++) {
        sun += share * sentOn(cosine, forward) * exp(-left * passed);
        left *= 0.28;
        share *= 0.36;
        forward *= 0.5;
    }
    // What comes from the sky gets into the open, and less into hollows
    float over = fullAt(bulkAt(scene, lie, shape, fine, blown, place + float3(0.0, 0.07, 0.0), away, false), away) * 0.10
               + fullAt(bulkAt(scene, lie, shape, fine, blown, place + float3(0.0, 0.26, 0.0), away, false), away) * 0.28;
    float sky = (0.25 + 0.75 * bulk.open) * mix(0.38, 1.0, exp(-0.16 * thickness * over));
    // What's in the shade is as blue as the sky over it, whatever the horizon is like
    float3 low = mix(float3(dot(scene.horizon.rgb, float3(0.25, 0.60, 0.15))), scene.horizon.rgb, 0.12);
    float3 high = mix(float3(dot(scene.zenith.rgb, float3(0.25, 0.60, 0.15))), scene.zenith.rgb, 0.74);
    float3 lit = scene.sun.rgb * 0.80 * sun + sky * (2.6 * high + 0.36 * low);
    // From above there's nothing to see of what's that far in
    return mix(lit, soakedAt(scene, bulk.deep) + 0.5 * scene.sun.rgb * sun, smoothstep(0.10, 0.34, bulk.deep));
}

// How far to the side of its shadow on the sea a cloud is, in kilometers for each it's up. As low
// as the sun is, a shadow would lie so far off that nobody could tell whose it is
static float2 asideOf(constant Scene &scene) {
    return 0.4 * normalize(scene.toSun.xz);
}

// How much of the sun gets past the clouds to that place on the sea
static float sunAt(constant Scene &scene, texture2d<float> lie, texture3d<float> shape, texture3d<float> fine, texture2d<float> blown, float3 place, float away, float turn) {
    const int many = 8;
    // It's no point, and there's haze around it: from that far up a shadow has no sharp edge. It
    // comes from somewhere else in it each time
    float2 aside = asideOf(scene);
    float3 way = normalize(float3(aside.x, 1.0, aside.y)) + 0.048 * float3(cos(40.0 * turn), 0.0, sin(40.0 * turn)) * sqrt(fract(17.0 * turn));
    // The earth is round: a way that leads off from the lens gets up to the clouds sooner
    float rise = way.y + 2.0 * dot(place.xz - scene.lens.xz, way.xz) / globe;
    float step = (highest - lowest) / rise / float(many), passed = 0.0;
    for (int i = 0; i < many; i++) {
        float3 next = place + way * ((lowest - sea) / rise + (float(i) + turn) * step);
        passed += fullOver(bulkAt(scene, lie, shape, fine, blown, next, away, false), away, step);
    }
    // Most of what they send on goes nearly the same way as before, and still gets there through thin ones
    return exp(-0.34 * thickness * step * passed);
}

struct Seen {
    // What comes from the clouds, and how much of what's behind them
    float4 light [[color(0)]];
    // How far away they are, on the whole, and how many rays have come together there. Then
    // how much of the sun gets to the sea that's behind them, for as many rays as say so
    float4 away [[color(1)]];
};

fragment Seen aloftClouds(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]],
                          texture3d<float> shape [[texture(0)]], texture3d<float> fine [[texture(1)]], texture2d<float> lie [[texture(2)]],
                          texture2d<float> blown [[texture(3)]]) {
    // Somewhere else in the pixel each time
    float3 way = wayAt(scene.frame.xy, in.at);
    way.xy += scene.turn.xy;
    way = normalize(way);
    // And from somewhere else in its first step: another share of it each time that a ray
    // comes by the same place
    float turn = fract(scatter(in.position.xy) + scene.turn.z);
    float cosine = dot(way, scene.toSun.xyz);

    // From where the first clouds can be to where the last can
    float from = 0.0, to = scene.bank.x * 1.25 / length(way.xz);
    if (way.y > 0.0) {
        from = max((lowest - scene.lens.y) / way.y, 0.0);
        to = min(to, (highest - scene.lens.y) / way.y);
    } else if (scene.lens.y < lowest) {
        to = -1.0;
    } else {
        if (scene.lens.y > highest) {
            from = downTo(highest, scene.lens.xyz, way);
            if (from < 0.0) to = -1.0;
        }
        float out = downTo(lowest, scene.lens.xyz, way);
        if (out > 0.0) to = min(to, out);
    }

    float3 air = airAt(scene, way);
    // The mist that the lens is in is brighter toward where the light comes from, and the
    // further up it is. It's in shreds that go by
    float within = smoothstep(-0.10, 0.10, scene.lens.y) * (1.0 - smoothstep(0.70, 1.0, scene.lens.y));
    float3 mist = float3(0.0);
    if (within > 0.0 || scene.bank.y > 0.0) {
        float drift = 1.5 * (shape.sample(tiles, (scene.lens.xyz + 0.34 * way).xzy / 1.6, level(0.0)).r - 0.5)
                    + 0.9 * (shape.sample(tiles, (scene.lens.xyz + 0.20 * way).zyx / float3(0.8, 1.2, 0.8), level(0.0)).g - 0.66)
                    + 0.7 * (shape.sample(tiles, (scene.lens.xyz + 0.11 * way).yzx / float3(0.8, 0.5, 0.5), level(0.5)).b - 0.66);
        mist = soakedAt(scene, 0.46 - scene.lens.y) * (1.10 + 0.44 * way.y + 0.16 * cosine + 0.8 * drift + 0.34 * smoothstep(0.34, 0.66, scene.lens.y));
    }
    float3 light = float3(0.0);
    float left = 1.0, t = from, sum = 0.0;
    for (int i = 0; i < 150;) {
        // It's on its way until it's through one of them, or until that has taken most of it. All it
        // has come through by then is lit as one place: from step to step there's hardly a difference
        float share = 0.0, at = 0.0, open = 0.0, deep = 0.0, least = mix(0.6, 0.2, smoothstep(4.0, 12.0, t)) * left;
        for (bool isThrough = false; i < 150 && !isThrough; i++) {
            // Far off they'd be smaller than a step. It'd be up to chance which of them it finds and
            // how deep in, and another each time: they'd never come to rest. It takes shorter ones there
            float step = max(0.0085 * t + 0.00022 * t * t, 0.008) / (1.0 + 2.0 * smoothstep(12.0, 24.0, t)), next = t + turn * step, most = 2.0 * step;
            if (next > to || left < 0.015) {
                i = 150;
                break;
            }
            float3 place = scene.lens.xyz + way * next;
            Bulk bulk = bulkAt(scene, lie, shape, fine, blown, place, next, true);
            bool isOut = bulk.in <= 0.0 || bulk.left <= 0.0;
            // Where there are none it's on to where there can be some
            if (bulk.in <= 0.0) step = max(-clamp(0.055 * t, 0.6, 1.4) * bulk.in, step);
            if (scene.bank.y > 0.0) {
                // It's as high as they are, fills the hollows, and there's none of it far off
                float there = max(smoothstep(-0.10, 0.14, bulk.deep), 1.0 - smoothstep(0.45, 1.0, place.y)) * (1.0 - smoothstep(0.7, 1.7, next * length(way.xz)));
                float clear = exp(-18.0 * scene.bank.y * there * step);
                light += left * (1.0 - clear) * mist;
                sum += left * (1.0 - clear) * next;
                left *= clear;
            } else {
                step = max(step, min(0.125 * t, 1.5) * bulk.gap);
            }
            // Behind where a gust has torn them there's another piece before long. It'd go right past that
            if (bulk.torn > 0.0) step = min(step, most);
            t += step;
            if (isOut) {
                isThrough = share > 0.0;
                continue;
            }
            // Right around the lens there's only the mist, or it'd be out of them all at once
            float part = left * (1.0 - exp(-thickness * fullAt(bulk, next) * smoothstep(0.04, 0.34, next) * step));
            share += part;
            at += part * next;
            open += part * bulk.open;
            deep += part * bulk.deep;
            left -= part;
            isThrough = left < least;
        }
        // It's not worth it for next to nothing
        if (share < 0.0005) continue;
        at /= share;
        Bulk bulk = Bulk();
        bulk.open = open / share;
        bulk.deep = deep / share;
        float3 place = scene.lens.xyz + way * at;
        float3 lit = litAt(scene, lie, shape, fine, blown, place, at, cosine, bulk);
        // It gets lost in the haze far off, before they come to an end there. What's all around the
        // lens is as bright as the mist
        lit = mix(mix(air, lit, clearAt(scene, place.y, at) * (1.0 - smoothstep(60.0, 150.0, at))), mist, within * exp(-7.0 * at));
        light += share * lit;
        sum += share * at;
    }
    // What's nearly covered is
    left = left < 0.015 ? 0.0 : left;
    // The sea is behind them once the lens is over them: how that looks is up to what's shown in the end
    float down = scene.bank.z > 0.5 ? downTo(sea, scene.lens.xyz, way) : -1.0;
    Seen seen;
    seen.light = float4(light, 1.0 - left);
    // Where there are none it's as far as their tops would be. The sea goes by more slowly: with that
    // in it, their edges would be looked for where they weren't
    float there = scene.bank.z > 0.5 ? downTo(0.42, scene.lens.xyz, way) : -1.0;
    seen.away = float4(left < 0.999 ? sum / (1.0 - left) : there > 0.0 ? there : 120.0, 1.0, 1.0, 0.0);
    if (down > 0.0 && left > 0.0) {
        float3 place = scene.lens.xyz + way * down;
        float open = 0.0;
        if (scene.blown.y > 0.0 && there > 0.0) {
            // Where a gust opens them it sweeps the shadows on the sea away too: those of others
            // would show there, and look as if they had been left behind
            float4 from = blown.sample(bounded, blownTo(scene, scene.lens.xz + way.xz * there), level(0.0));
            place.xz += from.xz * (down / there);
            open = smoothstep(0.1, 0.7, from.w);
        }
        seen.away.zw = float2(mix(sunAt(scene, lie, shape, fine, blown, place, down, turn), 1.0, open), 1.0);
    }
    return seen;
}

// Where on the picture before this one it was, what's at `place` from the lens. Off it if it was behind that
static float2 beforeAt(constant Scene &scene, float3 place) {
    place += scene.moved.xyz;
    return place.z > 0.0 ? float2(0.5 + 0.5 * place.x / place.z / scene.frame.z, 0.5 - 0.5 * place.y / place.z / scene.frame.w) : float2(-1.0);
}

// What's been found until now, with what's new in it. There are several places for each ray,
// and each of them goes by the rays that came close to it
fragment Seen aloftGathered(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]],
                            texture2d<float> fresh [[texture(0)]], texture2d<float> freshAway [[texture(1)]],
                            texture2d<float> before [[texture(2)]], texture2d<float> beforeAway [[texture(3)]], texture2d<float> driven [[texture(4)]]) {
    // The picture before can have been another size, about the same middle
    float2 few = float2(fresh.get_width(), fresh.get_height()), many = in.position.xy / in.at, others = float2(before.get_width(), before.get_height());
    // The rays went through here, in pixels of the coarser picture
    float2 at = in.at * few;
    float2 shift = float2(scene.turn.x / scene.frame.x, -scene.turn.y / scene.frame.y) * 0.5 * few;
    int2 middle = int2(floor(at - shift));
    float4 sum = float4(0.0), close = float4(0.0), mean = float4(0.0), square = float4(0.0);
    float2 sun = float2(0.0), around = float2(0.0);
    float weights = 0.0, worth = 0.0, away = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            int2 cell = clamp(middle + int2(x, y), int2(0), int2(few) - 1);
            float4 one = fresh.read(uint2(cell));
            float2 off = float2(middle + int2(x, y)) + 0.5 + shift - at;
            float weight = exp(-2.6 * dot(off, off));
            float4 far = freshAway.read(uint2(cell));
            sum += weight * one;
            away += weight * far.x;
            around += weight * float2(far.z, 1.0) * far.w;
            weights += weight;
            off *= many / few;
            weight = exp(-1.3 * dot(off, off));
            close += weight * one;
            sun += weight * float2(far.z, 1.0) * far.w;
            worth += weight;
            mean += one;
            square += one * one;
        }
    }
    sum /= weights;
    away /= weights;
    mean /= 9.0;

    // Where that was in the picture before, and how far it has come by the lens
    float3 way = normalize(wayAt(scene.frame.xy, in.at));
    float2 old = beforeAt(scene, way * away);
    float pace = length((old - 0.5) * others - (in.at - 0.5) * many), lost = 0.0;
    if (scene.blown.y > 0.0) {
        // And by a gust. Where that tears them, or while they fly, what's been found is no longer true
        float4 since = driven.sample(bounded, blownTo(scene, scene.lens.xz + way.xz * away), level(0.0));
        float2 gone = beforeAt(scene, way * away - since.xyz);
        float blown = length((gone - old) * others);
        lost = max(saturate(30.0 * since.w), smoothstep(0.5, 3.0, blown));
        pace += blown;
        old = gone;
    }
    // Where none came close, all of those around have a little say. They have it all where there's
    // nothing else to go by
    float least = mix(0.03, 3.0, lost);
    Seen seen;
    seen.light = (close + least * sum) / (worth + least);
    seen.away = float4(away, worth + 0.03, 0.0, 0.0);
    if (scene.moved.w > 0.0 && all(old > 0.0) && all(old < 1.0)) {
        // It lasts as long as it stays in place: that's longest far off, where they're so small that
        // it takes the most rays for them to come to rest
        float still = 1.0 - saturate(pace / 0.2);
        float4 kept = enlarged(before, old);
        // By night there's so little light that it's a matter of how much there is
        float4 room = mix(2.2 + 3.8 * still, 1.2, saturate(0.4 * pace)) * sqrt(max(square / 9.0 - mean * mean, 0.0)) + 0.0002 + 0.012 * mean;
        kept = clamp(kept, mean - room, mean + room);
        float2 last = beforeAway.sample(smooth, old).xy;
        float count = min(min(last.y, scene.moved.w), mix(7.0 + 21.0 * still, 0.7, saturate(0.16 * pace))) * (1.0 - lost);
        seen.light = mix(kept, seen.light, seen.away.y / (count + seen.away.y));
        seen.away.xy = float2(mix(last.x, away, 0.2), count + seen.away.y);
    }
    // The shadows on the sea are further away than the clouds, and went by more slowly
    float down = scene.bank.z > 0.5 ? downTo(sea, scene.lens.xyz, way) : -1.0, gone = 0.0;
    float3 place = way * down;
    if (scene.blown.y > 0.0 && down > 0.0) {
        // A gust takes them along, as it does the clouds they're seen between and those they belong to
        float there = downTo(0.42, scene.lens.xyz, way);
        float4 here = driven.sample(bounded, blownTo(scene, scene.lens.xz + way.xz * there), level(0.0));
        float4 over = driven.sample(bounded, blownTo(scene, scene.lens.xz + place.xz + asideOf(scene) * (0.2 - sea)), level(0.0));
        float2 still = beforeAt(scene, place);
        place.xz -= here.xz * (down / there) + over.xz;
        gone = max(saturate(30.0 * max(here.w, over.w)), smoothstep(0.5, 3.0, length((beforeAt(scene, place) - still) * others)));
    }
    seen.away.zw = sun + mix(0.03, 1.0, gone) * around;
    old = beforeAt(scene, place);
    if (scene.moved.w > 0.0 && down > 0.0 && all(old > 0.0) && all(old < 1.0)) {
        float2 last = enlarged(beforeAway, old).zw;
        seen.away.zw += last * min(8.0 * (1.0 - gone) / max(last.y, 1e-3), 1.0);
    }
    return seen;
}
