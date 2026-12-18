//
//  main.swift
//  App Store product page header
//
//  Turns the render app's screenshots into the header video: checks each
//  one against the frame number it shows, cuts the canvas out of it, scales
//  that up to the header's size, and writes the frames out as H.264 with a
//  silent audio track.
//
//  Usage: encode <frames directory> <frames per second> <output.mp4>
//

import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// The size App Store Connect takes a product page header video at.
let headerSize = CGSize(width: 3840, height: 1646)
/// The encoder's constant quality, from 0 to 1. At 0.9 nothing is lost but
/// the noise the simulator dithers its gradients with, which would take
/// five times the data to keep; the App Store encodes its own copies from
/// this one anyway.
let videoQuality = 0.9
let audioSampleRate = 48_000

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("encode: \(message)\n".utf8))
    exit(1)
}

/// The number a screenshot shows under its canvas, or nil if it shows none.
func frameNumber(in screenshot: CIImage, context: CIContext) -> Int? {
    let scale = screenshot.extent.width / CaptureLayout.canvasSize.width
    let cell = CaptureLayout.numberCell * scale
    let cellCount = CaptureLayout.numberBitCount + 2
    // One row of pixels through the middle of the squares. Core Image's y
    // runs up.
    let row = CGRect(
        x: CaptureLayout.numberOrigin.x * scale,
        y: screenshot.extent.height - CaptureLayout.numberOrigin.y * scale - cell / 2,
        width: cell * CGFloat(cellCount),
        height: 1
    ).integral
    var pixels = [UInt8](repeating: 0, count: Int(row.width) * 4)
    context.render(screenshot, toBitmap: &pixels, rowBytes: pixels.count, bounds: row, format: .RGBA8, colorSpace: nil)

    let squares = (0..<cellCount).map { index in
        pixels[Int((CGFloat(index) + 0.5) * cell) * 4] > 127
    }
    guard squares[0], !squares[1] else { return nil }
    return squares.dropFirst(2).enumerated().reduce(0) { number, bit in
        bit.element ? number | 1 << bit.offset : number
    }
}

/// The canvas of a screenshot, at the header's size.
func headerImage(from screenshot: CIImage) -> CIImage {
    let scale = screenshot.extent.width / CaptureLayout.canvasSize.width
    let canvas = CGRect(
        x: 0,
        y: screenshot.extent.height - CaptureLayout.canvasSize.height * scale,
        width: CaptureLayout.canvasSize.width * scale,
        height: CaptureLayout.canvasSize.height * scale
    )
    let verticalScale = headerSize.height / canvas.height

    let filter = CIFilter.lanczosScaleTransform()
    filter.inputImage = screenshot
        .cropped(to: canvas)
        .transformed(by: CGAffineTransform(translationX: -canvas.minX, y: -canvas.minY))
        // So the scaling finds the canvas's own colors past its edges,
        // rather than nothing
        .clampedToExtent()
    filter.scale = Float(verticalScale)
    filter.aspectRatio = Float(headerSize.width / canvas.width / verticalScale)
    guard let scaled = filter.outputImage else { fail("couldn't scale a frame") }
    return scaled.cropped(to: CGRect(origin: .zero, size: headerSize))
}

/// Silence from one sample to another, for the audio track.
func silence(from start: Int, to end: Int) throws -> CMSampleBuffer {
    let bytesPerFrame = 4
    let format = try CMAudioFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
        mSampleRate: Float64(audioSampleRate),
        mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        mBytesPerPacket: UInt32(bytesPerFrame),
        mFramesPerPacket: 1,
        mBytesPerFrame: UInt32(bytesPerFrame),
        mChannelsPerFrame: 2,
        mBitsPerChannel: 16,
        mReserved: 0
    ))
    let data = try CMBlockBuffer(length: (end - start) * bytesPerFrame)
    try data.fillDataBytes(with: 0)
    let timing = CMSampleTimingInfo(
        duration: CMTime(value: 1, timescale: CMTimeScale(audioSampleRate)),
        presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: CMTimeScale(audioSampleRate)),
        decodeTimeStamp: .invalid
    )
    return try CMSampleBuffer(
        dataBuffer: data,
        formatDescription: format,
        numSamples: end - start,
        sampleTimings: [timing],
        sampleSizes: [bytesPerFrame]
    )
}

/// Writes the screenshots at `frameURLs`, in order, out as the header video.
func writeVideo(from frameURLs: [URL], framesPerSecond: Int, to outputURL: URL) throws {
    // The screenshots are sRGB and the video is Rec. 709. They're converted
    // here, into the color space a player takes a Rec. 709 picture to be
    // in, so the header plays in the app's colors. That isn't
    // CGColorSpace.itur_709, whose gamma is 2.4 where a player's is 1.961:
    // written in that, the video would play washed out.
    let videoColor = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]
    let pixelColor = [
        kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
        kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
        kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
    ] as CFDictionary
    guard let videoColorSpace = CVImageBufferCreateColorSpaceFromAttachments(pixelColor)?.takeRetainedValue() else {
        fail("no Rec. 709 color space")
    }
    let context = CIContext(options: [.workingFormat: CIFormat.RGBAh, .cacheIntermediates: false])

    try? FileManager.default.removeItem(at: outputURL)
    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
    // The file's index up front, for streaming
    writer.shouldOptimizeForNetworkUse = true

    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(headerSize.width),
        AVVideoHeightKey: Int(headerSize.height),
        AVVideoColorPropertiesKey: videoColor,
        AVVideoCompressionPropertiesKey: [
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoQualityKey: videoQuality,
            AVVideoExpectedSourceFrameRateKey: framesPerSecond,
            // A key frame every second
            AVVideoMaxKeyFrameIntervalKey: framesPerSecond,
        ] as [String: Any],
    ])
    // Whole ticks to a frame at 30 and at 60 frames per second
    videoInput.mediaTimeScale = 600
    let frameDuration = CMTime(value: CMTimeValue(600 / framesPerSecond), timescale: 600)
    let pixelBuffers = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: videoInput,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(headerSize.width),
            kCVPixelBufferHeightKey as String: Int(headerSize.height),
        ]
    )

    // The header plays muted, and App Store Connect asks for no sound; the
    // silent track is there for whatever expects a video to have one.
    let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: audioSampleRate,
        AVNumberOfChannelsKey: 2,
        AVEncoderBitRateKey: 128_000,
    ])

    writer.add(videoInput)
    writer.add(audioInput)
    guard writer.startWriting() else { fail("couldn't start writing: \(String(describing: writer.error))") }
    writer.startSession(atSourceTime: .zero)

    // The writer takes its two tracks in step, and stops taking one while
    // it waits for more of the other. So the silence goes in whenever
    // there's room for it, a second at a time, and is finished with as soon
    // as it's all in: the picture never waits for a turn of the silence's,
    // and the writer never for more silence than there is.
    let silentSampleCount = frameURLs.count * audioSampleRate / framesPerSecond
    var silentSamplesWritten = 0
    func writeSilenceIfReady() throws {
        while silentSamplesWritten < silentSampleCount, audioInput.isReadyForMoreMediaData {
            let end = min(silentSamplesWritten + audioSampleRate, silentSampleCount)
            guard audioInput.append(try silence(from: silentSamplesWritten, to: end)) else {
                fail("couldn't write the silence: \(String(describing: writer.error))")
            }
            silentSamplesWritten = end
            if end == silentSampleCount {
                audioInput.markAsFinished()
            }
        }
    }
    let pause = 0.002

    for (index, url) in frameURLs.enumerated() {
        let buffer = autoreleasepool { () -> CVPixelBuffer in
            guard let screenshot = CIImage(contentsOf: url) else { fail("couldn't read \(url.lastPathComponent)") }
            // A screenshot taken too early would show the frame before
            guard frameNumber(in: screenshot, context: context) == index else {
                fail("\(url.lastPathComponent) doesn't show frame \(index)")
            }

            guard let pool = pixelBuffers.pixelBufferPool else { fail("no pixel buffers to draw into") }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { fail("no pixel buffer to draw frame \(index) into") }
            CVBufferSetAttachments(buffer, pixelColor, .shouldPropagate)
            context.render(
                headerImage(from: screenshot),
                to: buffer,
                bounds: CGRect(origin: .zero, size: headerSize),
                colorSpace: videoColorSpace
            )
            return buffer
        }

        try writeSilenceIfReady()
        while !videoInput.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: pause)
            try writeSilenceIfReady()
        }
        let time = CMTimeMultiply(frameDuration, multiplier: Int32(index))
        guard pixelBuffers.append(buffer, withPresentationTime: time) else {
            fail("couldn't write frame \(index): \(String(describing: writer.error))")
        }
    }
    videoInput.markAsFinished()

    try writeSilenceIfReady()
    while silentSamplesWritten < silentSampleCount {
        Thread.sleep(forTimeInterval: pause)
        try writeSilenceIfReady()
    }
    writer.endSession(atSourceTime: CMTimeMultiply(frameDuration, multiplier: Int32(frameURLs.count)))
    let finished = DispatchSemaphore(value: 0)
    writer.finishWriting { finished.signal() }
    finished.wait()
    guard writer.status == .completed else { fail("couldn't finish writing: \(String(describing: writer.error))") }
}

/// What the video at `url` holds, read back from the file.
func summary(ofVideoAt url: URL) async throws -> String {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { fail("the video has no picture") }
    let (size, frameRate) = try await track.load(.naturalSize, .nominalFrameRate)
    let duration = try await asset.load(.duration)
    let megabytes = Double(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) / 1_000_000
    return String(
        format: "%.0f x %.0f, %.0f frames per second, %.2f seconds, %.1f MB",
        size.width, size.height, frameRate, duration.seconds, megabytes
    )
}

guard CommandLine.arguments.count == 4, let framesPerSecond = Int(CommandLine.arguments[2]), framesPerSecond > 0 else {
    fail("usage: encode <frames directory> <frames per second> <output.mp4>")
}
let framesURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[3])

let frameURLs = try FileManager.default
    .contentsOfDirectory(at: framesURL, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "png" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
guard !frameURLs.isEmpty else { fail("no frames in \(framesURL.path)") }

// The writer keeps a working copy of the video beside it until it's let go
// of, which the pool sees to before the tool is done
try autoreleasepool {
    try writeVideo(from: frameURLs, framesPerSecond: framesPerSecond, to: outputURL)
}
print("\(outputURL.path): \(try await summary(ofVideoAt: outputURL))")
