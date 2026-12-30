//
//  AloftSky.metal
//  touchtime
//
//  What's behind the clouds once the lens is over them, and how all of it gets on the
//  screen.
//

#include "Aloft.h"

using namespace aloft;

vertex AloftScreen aloftScreen(uint corner [[vertex_id]]) {
    AloftScreen out;
    out.at = float2((corner << 1) & 2, corner & 2);
    out.position = float4(2.0 * out.at.x - 1.0, 1.0 - 2.0 * out.at.y, 0.0, 1.0);
    return out;
}

static float3 toDisplay(float3 light) {
    // The brightest is held short of white, and goes pale on the way there
    float top = max(light.x, max(light.y, light.z));
    const float knee = 0.42, most = 0.97;
    float held = top > knee ? most - (most - knee) * exp((knee - top) / (most - knee)) : top;
    float3 seen = mix(light * (held / max(top, 1e-4)), float3(held), 0.5 * smoothstep(0.8, 3.2, top));
    return pow(saturate(seen), 1.0 / 2.2);
}

// The stars, each a dot that a pixel or two see
static float3 starsAt(constant Scene &scene, float3 way, float pixel) {
    // They turn about a place in the sky up to the left
    const float3 pole = normalize(float3(-0.35, 0.62, 0.70));
    float c = cos(scene.stars.x), s = sin(scene.stars.x);
    float3 at = way * c + cross(pole, way) * s + pole * dot(pole, way) * (1.0 - c);
    float3 sum = float3(0.0);
    // Many faint ones, and a few that are bright
    for (int layer = 0; layer < 2; layer++) {
        float many = layer == 0 ? 62.0 : 27.0;
        float3 cell = floor(at * many);
        for (int i = 0; i < 8; i++) {
            float3 corner = cell + float3(i & 1, (i >> 1) & 1, (i >> 2) & 1);
            uint3 seed = uint3(int3(corner) + 4096) + uint(layer) * 977u;
            float3 there = drawn(seed), look = drawn(seed + 51u);
            if (look.z > (layer == 0 ? 0.16 : 0.07)) continue;
            float3 star = (corner + 0.8 * (there - 0.5)) / many;
            float off = length(star);
            if (abs(off - 1.0) > 0.5 / many) continue;
            float wide = 1.05 * pixel;
            float3 gap = star / off - at;
            float bright = layer == 0 ? 0.03 + 0.26 * pow(look.x, 3.0) : 0.30 + 1.1 * pow(look.x, 4.0);
            sum += bright * exp(-dot(gap, gap) / (wide * wide)) * mix(float3(0.78, 0.88, 1.12), float3(1.12, 0.96, 0.78), look.y * look.y);
        }
    }
    return sum;
}

// The sea is looked at aslant: there's more of it in a pixel away from the lens than across
constexpr sampler ripples(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));

// A picture of the sea that's `wide` kilometers from side to side, as it's seen there
static float4 laidOut(texture2d<float> picture, float2 at, float2 aside, float2 ahead, float wide, float2 gone = 0.0) {
    return picture.sample(ripples, at / wide + gone, gradient2d(aside / wide, ahead / wide));
}

// The sea under the clouds, seen that way and `away` from the lens. `lit` is how much of the sun
// gets there, and `pixel` how much there is to a pixel at a kilometer away
static float3 seaAt(constant Scene &scene, texture2d<float> waves, texture2d<float> wind, float3 way, float away, float lit, float pixel) {
    float2 at = scene.lens.xz + way.xz * away;
    float2 ahead = normalize(way.xz) * away * pixel / -way.y, aside = normalize(float2(way.z, -way.x)) * away * pixel;
    // The same turned. One picture over another that way, it doesn't show that they're the same again
    const float2x2 turned = float2x2(0.8, 0.6, -0.6, 0.8);
    float2 at2 = turned * at, ahead2 = turned * ahead, aside2 = turned * aside;

    // How rough it is: the wind comes in gusts, and in rows. On a slick it stays smooth
    float4 here = laidOut(wind, at, aside, ahead, 40.0), broad = laidOut(wind, at2, aside2, ahead2, 104.0);
    float rough = saturate(0.5 + 1.56 * (here.r - 0.5) + 1.17 * (broad.r - 0.5) + 0.52 * (here.g - 0.46));
    rough *= 1.0 - 0.85 * saturate(here.b + 0.6 * broad.b);

    // There's a swell, and shorter waves that come from another side. Only the longest of them can
    // be seen from up there: they're steeper than they'd be, for that
    float4 swell = laidOut(waves, at, aside, ahead, 5.2, scene.waves.xy), chop = laidOut(waves, at2, aside2, ahead2, 1.3, scene.waves.zw);
    float2 lean = mix(0.96, 5.12, rough) * (swell.xy + 0.75 * chop.xy * turned);

    // It has the sky in it, the more the lower it's looked at over it. Where it's rough it takes
    // that from higher up, and has less of it: a slick is paler than what's around it
    float3 upward = normalize(float3(-lean.x, 1.0, -lean.y)), back = reflect(way, upward);
    float lifted = 0.30 * rough;
    float3 mirrored = skyAt(scene, normalize(float3(back.x, lifted + (1.0 - lifted) * abs(back.y), back.z)));
    float much = 0.02 + mix(1.10, 0.36, rough) * pow(1.0 - saturate(-dot(way, upward)), 5.0);

    // What comes back up out of the water is blue, and greener in some places than in others. In a
    // shadow there's still the sky's light, and what soaks through the clouds
    float green = saturate(0.5 + 1.95 * (here.a + broad.a - 0.8));
    float3 deep = mix(float3(0.0030, 0.0250, 0.0700), float3(0.0060, 0.0440, 0.0860), green);
    deep *= exp(-1.17 * (rough - 0.5)) * max(1.0 + 5.0 * dot(lean, normalize(scene.toSun.xz)), 0.0);
    float3 color = deep * ((0.20 + 0.70 * lit) * scene.sun.rgb + 1.4 * scene.zenith.rgb + 0.3 * scene.horizon.rgb) + much * mirrored;

    // Where it blows the hardest some of them break, and are white
    float white = smoothstep(0.45, 1.0, rough) * (0.385 * swell.w + 0.275 * chop.w);
    color = mix(color, float3(0.36, 0.40, 0.42) * ((0.20 + 0.75 * lit) * scene.sun.rgb + 1.2 * scene.zenith.rgb + 0.5 * scene.horizon.rgb), white);

    if (scene.zenith.w > 0.0) {
        // Each wave has the sun in it for a moment: together they gleam. Waves that are too small
        // to see from there only make that wider. By night nothing else is as bright. There's some
        // of it in a shadow, of the haze that's bright around the sun
        float lost = 0.56 * (swell.z - dot(swell.xy, swell.xy) + chop.z - dot(chop.xy, chop.xy));
        float wide = (0.012 + lost) * exp(1.2 * (rough - 0.5));
        float3 facing = normalize(scene.toSun.xyz - way);
        float2 off = facing.xz / facing.y + 0.75 * (swell.xy + chop.xy * turned);
        float share = exp(-dot(off, off) / wide) / (M_PI_F * wide), mirror = 0.02 + 0.98 * pow(1.0 - saturate(dot(facing, -way)), 5.0);
        float gleam = mix(0.53, 1.3, scene.toSun.w) * share * mirror / (max(-way.y, 0.20) * pow(facing.y, 4.0));
        color += scene.zenith.w * (0.10 + 0.90 * lit) * gleam * scene.sun.rgb;
    }
    // The air under the clouds is in their shadow, too
    float3 clear = clearAt(scene, sea, away);
    return mix(airAt(scene, way) * (1.0 - 0.55 * (1.0 - lit) * clear), color, clear);
}

// What's behind the clouds there, which hide so much of it
static float3 behindAt(constant Scene &scene, texture2d<float> far, texture2d<float> waves, texture2d<float> wind, float2 at, float3 way, float pixel, float hidden) {
    float3 behind = float3(0.0);
    if (scene.bank.z > 0.5 && hidden < 0.999) {
        float down = downTo(sea, scene.lens.xyz, way);
        float2 sun = far.sample(smooth, at).zw;
        behind = down > 0.0 ? seaAt(scene, waves, wind, way, down, saturate(sun.x / max(sun.y, 1e-3)), pixel) : skyAt(scene, way);
    }
    if (scene.stars.y > 0.0 && way.y > 0.0) {
        behind += scene.stars.y * smoothstep(0.0, 0.16, way.y) * starsAt(scene, way, pixel);
    }
    return behind;
}

// What's nearest, in few pixels: out of focus there's no use for more
fragment float4 aloftNear(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]],
                          texture2d<float> clouds [[texture(0)]], texture2d<float> far [[texture(1)]],
                          texture2d<float> waves [[texture(2)]], texture2d<float> wind [[texture(3)]]) {
    float3 way = normalize(wayAt(scene.frame.xy, in.at));
    float pixel = length(fwidth(way)) * 0.7;
    float4 seen = clouds.sample(smooth, in.at);
    return float4(seen.rgb + (1.0 - saturate(seen.a)) * behindAt(scene, far, waves, wind, in.at, way, pixel, seen.a), 1.0);
}

// The same out of focus, but only along `way`
static float4 spreadOut(constant Scene &scene, texture2d<float> picture, float2 at, float2 way) {
    float2 step = 0.5 * spreadAt(scene, at) * way / float2(picture.get_width(), picture.get_height());
    float4 sum = float4(0.0);
    float weights = 0.0;
    for (int i = -6; i <= 6; i++) {
        float weight = exp(-0.125 * float(i * i));
        sum += weight * picture.sample(smooth, at + float(i) * step);
        weights += weight;
    }
    return sum / weights;
}

fragment float4 aloftAcross(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
    return spreadOut(scene, picture, in.at, float2(1.0, 0.0));
}

fragment float4 aloftAlong(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
    return spreadOut(scene, picture, in.at, float2(0.0, 1.0));
}

fragment float4 aloftShown(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]],
                           texture2d<float> clouds [[texture(0)]], texture2d<float> far [[texture(1)]],
                           texture2d<float> waves [[texture(2)]], texture2d<float> wind [[texture(3)]],
                           texture2d<float> close [[texture(4)]]) {
    float3 way = normalize(wayAt(scene.frame.xy, in.at));
    float pixel = length(fwidth(way)) * 0.7;
    float grain = (scatter(in.position.xy) - 0.5) / 255.0;
    // There's only as much to do as there's to see
    float near = nearAt(scene, in.at), soft = smoothstep(0.0, 1.0, spreadAt(scene, in.at));
    float4 seen = float4(0.0);
    if (soft < 1.0) {
        seen = in.at.y < scene.stars.z || in.at.y > scene.stars.w ? float4(0.0) : enlarged(clouds, in.at);
        seen.a = saturate(seen.a);
        float3 behind = behindAt(scene, far, waves, wind, in.at, way, pixel, seen.a);
        // Under them the app has its own sky behind it
        if (scene.bank.z < 0.5) return float4(saturate((toDisplay(seen.rgb / max(seen.a, 1e-3)) + grain) * seen.a), seen.a);
        seen.rgb += (1.0 - seen.a) * behind;
    }
    if (soft > 0.0) seen.rgb = mix(seen.rgb, enlarged(close, in.at).rgb, soft);
    // What's nearest is lost in the dark, as the water is. What's blue about it lasts longest
    float3 lost = scene.near.y * near * smoothstep(scene.near.w, 1.0, near) * float3(1.12, 1.0, 0.84);
    return float4(saturate(toDisplay(seen.rgb) * (1.0 - lost) + grain), 1.0);
}
