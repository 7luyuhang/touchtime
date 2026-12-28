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

// The sea under the clouds, seen that way and `away` from the lens. `lit` is how much of the sun
// gets there, and `pixel` how much there is to a pixel at a kilometer away
static float3 seaAt(constant Scene &scene, texture2d<float> waves, texture3d<float> shape, float3 way, float away, float lit, float pixel) {
    float2 at = scene.lens.xz + way.xz * away;
    float2 ahead = normalize(way.xz) * away * pixel / -way.y, aside = normalize(float2(way.z, -way.x)) * away * pixel;
    // There's a swell, and shorter waves that come from another side
    const float2x2 turned = float2x2(0.8, 0.6, -0.6, 0.8);
    float4 swell = waves.sample(ripples, at / 2.6 + scene.waves.xy, gradient2d(aside / 2.6, ahead / 2.6));
    float4 chop = waves.sample(ripples, turned * at / 0.65 + scene.waves.zw, gradient2d(turned * aside / 0.65, turned * ahead / 0.65));
    float2 lean = 0.75 * (swell.xy + chop.xy * turned);
    // The wind comes in gusts
    float gusts = shape.sample(tiles, float3(at.x / 26.0, 0.31, at.y / 52.0), level(0.0)).r - 0.5;

    // It has the sky in it, the more the lower it's looked at over it. Its waves take some of
    // that from higher up
    float3 upward = normalize(float3(-lean.x, 1.0, -lean.y)), back = reflect(way, upward);
    float3 mirrored = skyAt(scene, normalize(float3(back.x, 0.10 + 0.9 * abs(back.y), back.z)));
    float much = 0.02 + 0.60 * pow(1.0 - saturate(-dot(way, upward)), 5.0);

    // What comes back up out of the water is blue. In a shadow there's still the sky's light, and
    // what soaks through the clouds
    float3 deep = float3(0.0046, 0.0320, 0.0760) * (1.0 + 0.9 * gusts + 4.0 * dot(lean, normalize(scene.toSun.xz)));
    float3 color = deep * ((0.20 + 0.70 * lit) * scene.sun.rgb + 1.4 * scene.zenith.rgb + 0.3 * scene.horizon.rgb) + much * mirrored;

    if (scene.zenith.w > 0.0) {
        // Waves that are too small to see from there make it rough instead, and the wind leaves
        // streaks of it smooth
        float lost = 0.56 * (swell.z + swell.w - dot(swell.xy, swell.xy) + chop.z + chop.w - dot(chop.xy, chop.xy));
        float streaks = shape.sample(tiles, float3((0.8 * at.x - 0.6 * at.y) / 10.4, 0.77, (0.6 * at.x + 0.8 * at.y) / 52.0), level(0.0)).r - 0.5;
        float rough = (0.012 + lost) * exp(1.6 * gusts + 1.5 * streaks);
        // Each wave has the sun in it for a moment: together they gleam. By night nothing else is as
        // bright. There's some of it in a shadow, of the haze that's bright around the sun
        float3 facing = normalize(scene.toSun.xyz - way);
        float2 off = facing.xz / facing.y + lean;
        float share = exp(-dot(off, off) / rough) / (M_PI_F * rough), mirror = 0.02 + 0.98 * pow(1.0 - saturate(dot(facing, -way)), 5.0);
        float gleam = mix(0.53, 1.3, scene.toSun.w) * share * mirror / (max(-way.y, 0.20) * pow(facing.y, 4.0));
        color += scene.zenith.w * (0.10 + 0.90 * lit) * gleam * scene.sun.rgb;
    }
    // The air under the clouds is in their shadow, too
    float3 clear = clearAt(scene, sea, away);
    return mix(airAt(scene, way) * (1.0 - 0.55 * (1.0 - lit) * clear), color, clear);
}

// What's behind the clouds there, which hide so much of it
static float3 behindAt(constant Scene &scene, texture2d<float> far, texture2d<float> waves, texture3d<float> shape, float2 at, float3 way, float pixel, float hidden) {
    float3 behind = float3(0.0);
    if (scene.bank.z > 0.5 && hidden < 0.999) {
        float down = downTo(sea, scene.lens.xyz, way);
        float2 sun = far.sample(smooth, at).zw;
        behind = down > 0.0 ? seaAt(scene, waves, shape, way, down, saturate(sun.x / max(sun.y, 1e-3)), pixel) : skyAt(scene, way);
    }
    if (scene.stars.y > 0.0 && way.y > 0.0) {
        behind += scene.stars.y * smoothstep(0.0, 0.16, way.y) * starsAt(scene, way, pixel);
    }
    return behind;
}

// What's nearest, in few pixels: out of focus there's no use for more
fragment float4 aloftNear(AloftScreen in [[stage_in]], constant Scene &scene [[buffer(0)]],
                          texture2d<float> clouds [[texture(0)]], texture2d<float> far [[texture(1)]],
                          texture2d<float> waves [[texture(2)]], texture3d<float> shape [[texture(3)]]) {
    float3 way = normalize(wayAt(scene.frame.xy, in.at));
    float pixel = length(fwidth(way)) * 0.7;
    float4 seen = clouds.sample(smooth, in.at);
    return float4(seen.rgb + (1.0 - saturate(seen.a)) * behindAt(scene, far, waves, shape, in.at, way, pixel, seen.a), 1.0);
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
                           texture2d<float> waves [[texture(2)]], texture3d<float> shape [[texture(3)]],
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
        float3 behind = behindAt(scene, far, waves, shape, in.at, way, pixel, seen.a);
        // Under them the app has its own sky behind it
        if (scene.bank.z < 0.5) return float4(saturate((toDisplay(seen.rgb / max(seen.a, 1e-3)) + grain) * seen.a), seen.a);
        seen.rgb += (1.0 - seen.a) * behind;
    }
    if (soft > 0.0) seen.rgb = mix(seen.rgb, enlarged(close, in.at).rgb, soft);
    // What's nearest is lost in the dark, as the water is. What's blue about it lasts longest
    float3 lost = scene.near.y * near * smoothstep(scene.near.w, 1.0, near) * float3(1.12, 1.0, 0.84);
    return float4(saturate(toDisplay(seen.rgb) * (1.0 - lost) + grain), 1.0);
}
