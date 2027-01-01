//
//  AloftPainter.swift
//  touchtime
//
//  Has the GPU make the clouds and draw them: see AloftNoise.metal, Aloft.metal and
//  AloftSky.metal for how.
//

import CoreGraphics
import Foundation
import Metal
import simd

/// How the clouds are looked at.
nonisolated struct AloftPane: Equatable {
    /// The size of what's drawn, in points: that of the screen, or more while that turns.
    /// The screen is in the middle of it.
    var size: CGSize
    var screen: CGSize

    /// The lens is the one the water is looked at with.
    var focal: CGFloat { WaterCamera.focal(in: CGSize(width: screen.width, height: screen.height / 2)) }

    /// How far there's something to see to the side and up, as a share of how far away
    /// it is.
    var reach: SIMD2<Float> { SIMD2(Float(size.width / 2 / focal), Float(size.height / 2 / focal)) }
}

/// Where the lens is at a moment.
nonisolated struct AloftMoment {
    /// In seconds.
    var time: Double
    /// How far it has come over the clouds, in kilometers.
    var gone: Double
    /// How far up it is, from 0 at the water to 1 over the clouds.
    var rise: Double
    /// The gusts that drive them apart, from the first on.
    var gusts: [AloftGust] = []

    /// The lens among the clouds. It goes ahead as it rises.
    var lens: SIMD3<Float> { SIMD3(Float(spot.x), height, Float(spot.y + 1.4 * rise)) }

    /// Where it has come to over them, in kilometers: to the right, and away. They come toward it,
    /// as the water does. It's not quite straight ahead, or there'd be much the same ones again
    /// every ten minutes.
    private var spot: SIMD2<Double> {
        let far = gone * SIMD2(0.03, 1)
        return SIMD2(far.x.truncatingRemainder(dividingBy: Self.all), far.y.truncatingRemainder(dividingBy: Self.all))
    }
    /// How far that is from where it set out, without starting over, and with how far it goes
    /// ahead as it rises.
    var way: SIMD2<Double> { gone * SIMD2(0.03, 1) + SIMD2(0, 1.4 * rise) }
    /// After so many kilometers, either way, all of it is the same again. There's no room for
    /// more of them on the GPU.
    static let all = 2080.0

    /// How fast it goes over them, in kilometers a second: the faster the higher it is, or they'd
    /// seem to stand still from up there.
    var pace: Double { 0.08 * max(over / 1.5, 1) }

    /// In kilometers from the undersides of the clouds. It begins closer to them than the sea is,
    /// for them to come into sight soon. It's slower while it's in them, and once it's out it's
    /// higher and higher in the same time, until they're far below: 12 over the sea, where the
    /// stratosphere begins.
    var height: Float { Float(over) }
    private var over: Double {
        let (middle, wide) = (0.54, 0.14)
        return -2.2 + 5.126 * rise - 2.926 * wide * 0.8862 * (erf((rise - middle) / wide) + 1) + 5.8 * pow(max(rise - 0.62, 0) / 0.38, 3)
    }

    /// Whether it's far enough up for nothing to be left of what's at the water.
    var isOver: Bool { height > 0.30 }

    /// Between where on the screen there can be any, from the top at 0 to the bottom at 1:
    /// they're all on one side of the horizon, unless it's in them.
    var rows: ClosedRange<Float> { height > 1 ? 0.49...1 : height < -0.12 ? 0...0.51 : 0...1 }

    /// How far around it there are clouds. While it's under them they're all over the
    /// water's sky, which is clear: they're only where that isn't seen from the water.
    var bank: Float { isOver ? 130 : 2.3 }

    /// Where it gets through them, how far around that there's sure to be a cloud, and how
    /// closed that is. From above that's never to be seen once the lens is up there.
    var gate: SIMD4<Float> { SIMD4(Float(spot.x), Float(spot.y + 1.4 * 0.6), isOver ? 1.1 : 3, isOver ? 0.58 : 0.46) }

    /// How much of what's nearest is given up for what's further off, from 0 to 1: nothing among
    /// the clouds, where that's all there is.
    var near: Float { simd_smoothstep(1, 5, height) }

    /// How thick the mist is that it's in: there's nothing to see through it in the
    /// middle of the clouds, where one sky makes way for the other.
    var mist: Float {
        // A little of it already hides a lot, so it's by a share that there's less with each meter
        let thick = min(exp(19 * (over - 0.20)), exp(13 * (0.40 - over)), 1)
        return thick > 0.0005 ? Float(thick) : 0
    }
}

nonisolated final class AloftPainter: @unchecked Sendable {
    /// What's the same for the whole picture. Aloft.h has its twin.
    private struct Scene {
        var frame: SIMD4<Float>
        var lens: SIMD4<Float>
        var moved: SIMD4<Float>
        var turn: SIMD4<Float>
        var bank: SIMD4<Float>
        var gate: SIMD4<Float>
        var toSun: SIMD4<Float>
        var sun: SIMD4<Float>
        var zenith: SIMD4<Float>
        var horizon: SIMD4<Float>
        var sky: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var stars: SIMD4<Float>
        var waves: SIMD4<Float>
        var near: SIMD4<Float>
        var blown: SIMD4<Float>
    }

    /// Two pictures of the clouds: their light, and how far away they are, with how much of the
    /// sun they leave for the sea.
    private struct Picture {
        let light: MTLTexture, away: MTLTexture

        init?(on device: MTLDevice, width: Int, height: Int) {
            func canvas(_ format: MTLPixelFormat) -> MTLTexture? {
                let wanted = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
                wanted.usage = [.renderTarget, .shaderRead]
                wanted.storageMode = .private
                return device.makeTexture(descriptor: wanted)
            }
            guard let light = canvas(.rgba16Float), let away = canvas(.rgba16Float) else { return nil }
            (self.light, self.away) = (light, away)
        }

        var size: SIMD2<Int> { SIMD2(light.width, light.height) }
    }

    /// What's drawn on, for a view of one size.
    private struct Room {
        /// The rays of one picture, and what has come together over a few.
        let fresh: Picture
        var gathered: Picture, before: Picture
        /// What's nearest, out of focus. It takes two to get it there.
        let close: Picture
    }

    /// What the last picture was like, for the next to go on from it.
    private struct Last {
        var lens: SIMD3<Float>
        var reach: SIMD2<Float>
        var isOver: Bool
        var light: AloftLight
        var gusts: [AloftGust]
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let clouds: MTLRenderPipelineState, gathers: MTLRenderPipelineState, shown: MTLRenderPipelineState
    private let near: MTLRenderPipelineState, across: MTLRenderPipelineState, along: MTLRenderPipelineState, blows: MTLRenderPipelineState
    private let shape: MTLTexture, fine: MTLTexture, lie: MTLTexture, waves: MTLTexture, wind: MTLTexture
    /// Where the gusts have driven them, and how far since the picture before.
    private let blown: Picture
    private var room: Room?
    private var last: Last?
    private var count = 0

    static let format = MTLPixelFormat.bgra8Unorm
    /// How much of them is gaps.
    private static let open: Float = 0.34
    /// How far what's at the lower edge of the screen is out of focus, as a share of the focal
    /// length, and how much of its light is lost. It's less and less further up, until so far
    /// down from the horizon there's nothing of it.
    private static let spread: Float = 0.0045, lost: Float = 0.65, begins: Float = 0.25
    /// How much the sun gleams in the sea, and the moon by night: 0 for not at all, and 1 for as
    /// much as it would.
    private static let gleam: Float = 0

    /// How finely they're drawn, each way: how many rays there are to a point, in how many
    /// places they come together, and how many pixels there are.
    struct Fineness: Equatable {
        var rays: CGFloat
        var places: CGFloat
        var scale: CGFloat

        static let best = Fineness(rays: 0.5, places: 2, scale: 3)
        /// What's next if that takes too long.
        var coarser: Fineness? {
            self == .best ? Fineness(rays: 0.42, places: 1.5, scale: 2) : rays > 0.4 ? Fineness(rays: 0.33, places: 1.2, scale: 2) : nil
        }
    }

    init?(device: MTLDevice, library: MTLLibrary) {
        guard let queue = device.makeCommandQueue(), let commands = queue.makeCommandBuffer() else { return nil }
        (self.device, self.queue) = (device, queue)
        func step(_ name: String, _ formats: [MTLPixelFormat]) -> MTLRenderPipelineState? {
            let wanted = MTLRenderPipelineDescriptor()
            wanted.vertexFunction = library.makeFunction(name: "aloftScreen")
            wanted.fragmentFunction = library.makeFunction(name: name)
            for (index, format) in formats.enumerated() { wanted.colorAttachments[index].pixelFormat = format }
            return try? device.makeRenderPipelineState(descriptor: wanted)
        }
        guard let clouds = step("aloftClouds", [.rgba16Float, .rgba16Float]), let gathers = step("aloftGathered", [.rgba16Float, .rgba16Float]),
              let near = step("aloftNear", [.rgba16Float]), let across = step("aloftAcross", [.rgba16Float]), let along = step("aloftAlong", [.rgba16Float]),
              let shown = step("aloftShown", [Self.format]), let blows = step("aloftBlown", [.rgba16Float, .rgba16Float]),
              let blown = Picture(on: device, width: 192, height: 384)
        else { return nil }
        (self.clouds, self.gathers, self.shown) = (clouds, gathers, shown)
        (self.near, self.across, self.along) = (near, across, along)
        (self.blows, self.blown) = (blows, blown)

        // What they're made of
        func made(by name: String, side: Int) -> MTLTexture? {
            let wanted = MTLTextureDescriptor()
            wanted.textureType = .type3D
            wanted.pixelFormat = .rgba8Unorm
            (wanted.width, wanted.height, wanted.depth) = (side, side, side)
            wanted.mipmapLevelCount = 5
            wanted.usage = [.shaderRead, .shaderWrite]
            wanted.storageMode = .private
            guard let function = library.makeFunction(name: name), let pipeline = try? device.makeComputePipelineState(function: function),
                  let texture = device.makeTexture(descriptor: wanted), let encoder = commands.makeComputeCommandEncoder() else { return nil }
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(texture, index: 0)
            // The Simulator only takes threads in whole groups, and the sides are a whole number of them
            encoder.dispatchThreadgroups(MTLSize(width: side / 4, height: side / 4, depth: side / 4), threadsPerThreadgroup: MTLSize(width: 4, height: 4, depth: 4))
            encoder.endEncoding()
            guard let smaller = commands.makeBlitCommandEncoder() else { return nil }
            smaller.generateMipmaps(for: texture)
            smaller.endEncoding()
            return texture
        }
        guard let shape = made(by: "aloftShape", side: 128), let fine = made(by: "aloftFine", side: 64) else { return nil }
        (self.shape, self.fine) = (shape, fine)

        let wanted = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: 1024, height: 1024, mipmapped: false)
        wanted.usage = [.shaderRead, .shaderWrite]
        wanted.storageMode = .private
        guard let function = library.makeFunction(name: "aloftLie"), let pipeline = try? device.makeComputePipelineState(function: function),
              let lie = device.makeTexture(descriptor: wanted), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        self.lie = lie
        encoder.setComputePipelineState(pipeline)
        encoder.setTextures([lie, shape], range: 0..<2)
        encoder.dispatchThreadgroups(MTLSize(width: lie.width / 8, height: lie.height / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()

        // What the sea under them is made of
        func laidOut(by name: String, _ format: MTLPixelFormat) -> MTLTexture? {
            let wanted = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: 512, height: 512, mipmapped: true)
            wanted.usage = [.shaderRead, .shaderWrite]
            wanted.storageMode = .private
            guard let function = library.makeFunction(name: name), let pipeline = try? device.makeComputePipelineState(function: function),
                  let texture = device.makeTexture(descriptor: wanted), let encoder = commands.makeComputeCommandEncoder() else { return nil }
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(texture, index: 0)
            encoder.dispatchThreadgroups(MTLSize(width: texture.width / 8, height: texture.height / 8, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            encoder.endEncoding()
            guard let smaller = commands.makeBlitCommandEncoder() else { return nil }
            smaller.generateMipmaps(for: texture)
            smaller.endEncoding()
            return texture
        }
        guard let waves = laidOut(by: "aloftWaves", .rgba16Float), let wind = laidOut(by: "aloftWind", .rgba8Unorm) else { return nil }
        (self.waves, self.wind) = (waves, wind)
        commands.commit()
    }

    /// The clouds as they're seen in `pane` at that moment, in that light. Under them it's
    /// see-through where there are none.
    func draw(
        _ moment: AloftMoment, in light: AloftLight, on pane: AloftPane, fine: Fineness = .best, into target: MTLTexture, commands: MTLCommandBuffer
    ) {
        func pixels(_ each: CGFloat) -> SIMD2<Int> { SIMD2(max(Int((pane.size.width * each).rounded()), 1), max(Int((pane.size.height * each).rounded()), 1)) }
        let few = pixels(fine.rays), many = pixels(fine.places), points = pixels(1)
        // What has come together in another size, as when the screen turns: it goes on from that
        var old: Picture?
        if room?.fresh.size != few || room?.gathered.size != many {
            guard let fresh = Picture(on: device, width: few.x, height: few.y), let gathered = Picture(on: device, width: many.x, height: many.y),
                  let before = Picture(on: device, width: many.x, height: many.y), let close = Picture(on: device, width: points.x, height: points.y) else { return }
            old = room?.gathered
            room = Room(fresh: fresh, gathered: gathered, before: before, close: close)
        }
        guard var room else { return }
        (room.gathered, room.before) = (room.before, room.gathered)
        self.room = room
        let before = old ?? room.before
        count += 1

        func four(_ value: SIMD3<Float>, _ last: Float = 0) -> SIMD4<Float> { SIMD4(value, last) }
        func root(_ color: SIMD3<Float>) -> SIMD4<Float> { four(color.squareRoot()) }
        let lens = moment.lens, reach = pane.reach, high = Float(pane.size.height / pane.screen.height)
        let isNext = last.map { $0.isOver == moment.isOver } ?? false
        // What has come together until now was in the light of then: the more of that changes, the
        // sooner it has to go
        let lasts = 0.1 / max(last.map { light.difference(from: $0.light) } ?? 0, 0.0001)
        // It may have started over in between
        var moved = lens - (last?.lens ?? lens)
        for side in [0, 2] { moved[side] = remainder(moved[side], Float(AloftMoment.all)) }
        // What's the same again after 1
        func whole(_ part: Double) -> Float { Float(part - part.rounded(.down)) }
        // Somewhere else in its pixel each time: by these all of it is soon covered evenly
        func part(_ base: Int) -> Float {
            var (index, share, sum) = (count % 1024 + 1, Float(1), Float(0))
            while index > 0 {
                share /= Float(base)
                sum += share * Float(index % base)
                index /= base
            }
            return sum
        }
        let pixel = 2 * reach / SIMD2(Float(few.x), Float(few.y))
        // It's only from over the clouds that there are gusts to see
        let gusts = (moment.isOver ? moment.gusts : []).map { gust in
            gust.shown(at: moment, last: last?.gusts.first { $0.place == gust.place }?.age ?? 0)
        }
        var scene = Scene(
            frame: SIMD4(lowHalf: reach, highHalf: last?.reach ?? reach),
            lens: four(lens, whole(0.0011 * moment.time)),
            moved: four(moved, isNext ? lasts : 0),
            turn: SIMD4((part(2) - 0.5) * pixel.x, (part(3) - 0.5) * pixel.y, part(5), 2 * reach.y / Float(many.y)),
            bank: SIMD4(moment.bank, moment.mist, moment.isOver ? 1 : 0, Self.open), gate: moment.gate,
            toSun: four(light.toSun, light.night), sun: four(light.sun, light.glow),
            zenith: four(light.zenith, Self.gleam), horizon: four(light.horizon),
            sky: (root(light.sky[0]), root(light.sky[1]), root(light.sky[2]), root(light.sky[3]), root(light.sky[4])),
            stars: SIMD4(Float((moment.time / 86164 * 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)), light.stars, moment.rows.lowerBound, moment.rows.upperBound),
            waves: SIMD4(whole(-0.0013 * moment.time), whole(0.0026 * moment.time), whole(-0.0031 * moment.time), whole(0.0056 * moment.time)),
            near: SIMD4(Self.spread * Float(pane.focal) * moment.near, Self.lost * moment.near, high, Self.begins),
            blown: AloftGust.Shown.sight(of: gusts, from: lens, to: 1.1 * reach.x + 0.12)
        )
        last = Last(lens: lens, reach: reach, isOver: moment.isOver, light: light, gusts: moment.gusts)

        func pass(_ pipeline: MTLRenderPipelineState, into targets: [MTLTexture], from sources: [MTLTexture], rows: ClosedRange<Float> = 0...1) {
            let pass = MTLRenderPassDescriptor()
            for (index, target) in targets.enumerated() {
                pass.colorAttachments[index].texture = target
                pass.colorAttachments[index].loadAction = .clear
                pass.colorAttachments[index].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                pass.colorAttachments[index].storeAction = .store
            }
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(pipeline)
            let height = Float(targets[0].height), first = Int(rows.lowerBound * height)
            encoder.setScissorRect(MTLScissorRect(x: 0, y: first, width: targets[0].width, height: Int((rows.upperBound * height).rounded(.up)) - first))
            encoder.setFragmentBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
            if !gusts.isEmpty {
                encoder.setFragmentBytes(gusts, length: MemoryLayout<AloftGust.Shown>.stride * gusts.count, index: 1)
                encoder.setFragmentBytes([Int32(gusts.count)], length: MemoryLayout<Int32>.stride, index: 2)
            }
            encoder.setFragmentTextures(sources, range: 0..<sources.count)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
        if !gusts.isEmpty { pass(blows, into: [blown.light, blown.away], from: [shape]) }
        pass(clouds, into: [room.fresh.light, room.fresh.away], from: [shape, self.fine, lie, blown.light], rows: moment.rows)
        pass(
            gathers, into: [room.gathered.light, room.gathered.away],
            from: [room.fresh.light, room.fresh.away, before.light, before.away, blown.away], rows: moment.rows
        )
        let all = [room.gathered.light, room.gathered.away, waves, wind]
        if moment.near > 0 {
            let rows = 0.5 + 0.5 * Self.begins / high...1
            pass(near, into: [room.close.light], from: all, rows: rows)
            pass(across, into: [room.close.away], from: [room.close.light], rows: rows)
            pass(along, into: [room.close.light], from: [room.close.away], rows: rows)
        }
        pass(shown, into: [target], from: all + [room.close.light])
    }

    /// Lets go of what's only needed while it's seen.
    func rest() {
        (room, last) = (nil, nil)
    }
}
