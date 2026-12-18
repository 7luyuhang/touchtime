//
//  HeaderRenderApp.swift
//  App Store product page header
//
//  A simulator-only app that shows the header one frame at a time, for
//  render.sh to take a screenshot of each. Liquid Glass is drawn by the
//  system's compositor and shows up in no offscreen render, so the frames
//  are taken off the screen itself.
//

import SwiftUI

@main
struct HeaderRenderApp: App {
    @State private var stepper = FrameStepper()

    private let timeline: HeaderTimeline = {
        // render.sh's launch arguments: -frames 600 -fps 30
        let defaults = UserDefaults.standard
        let frameCount = defaults.integer(forKey: "frames")
        let framesPerSecond = defaults.double(forKey: "fps")
        precondition(frameCount > 0 && framesPerSecond > 0, "Launch with -frames and -fps, as render.sh does")
        return HeaderTimeline(frameCount: frameCount, framesPerSecond: framesPerSecond)
    }()

    var body: some Scene {
        WindowGroup {
            Stage(moment: timeline.moment(atFrame: stepper.frame), frame: stepper.frame)
                .task { await stepper.run() }
        }
    }
}

/// The screen: the header's canvas, and the frame's number under it for the
/// encoder to check each screenshot by.
private struct Stage: View {
    let moment: HeaderMoment
    let frame: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black

            HeaderScene(moment: moment)
                .frame(width: CaptureLayout.canvasSize.width, height: CaptureLayout.canvasSize.height)

            FrameNumber(frame: frame)
                .offset(x: CaptureLayout.numberOrigin.x, y: CaptureLayout.numberOrigin.y)
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
    }
}

/// The frame's number as `CaptureLayout` has it.
private struct FrameNumber: View {
    let frame: Int

    var body: some View {
        HStack(spacing: 0) {
            square(isOn: true)
            square(isOn: false)
            ForEach(0..<CaptureLayout.numberBitCount, id: \.self) { bit in
                square(isOn: (frame >> bit) & 1 == 1)
            }
        }
    }

    private func square(isOn: Bool) -> some View {
        Rectangle()
            .fill(isOn ? Color.white : Color.black)
            .frame(width: CaptureLayout.numberCell, height: CaptureLayout.numberCell)
    }
}

/// Shows the frame render.sh asks for, and says when it's on screen.
///
/// render.sh writes the number of the frame it wants into `request.txt` in
/// the app's Documents; once that frame has been on screen long enough to
/// have settled, the same number goes into `ready.txt`.
@Observable
private final class FrameStepper {
    private(set) var frame = 0

    /// How long a frame stays up before it's reported, for the compositor
    /// to have caught up with it.
    private static let settleTime: Duration = .milliseconds(150)
    private static let pollInterval: Duration = .milliseconds(4)

    @ObservationIgnored private let requestURL = URL.documentsDirectory.appending(path: "request.txt")
    @ObservationIgnored private let readyURL = URL.documentsDirectory.appending(path: "ready.txt")

    func run() async {
        try? FileManager.default.removeItem(at: readyURL)
        let clock = ContinuousClock()
        var shownAt = clock.now
        var reportedFrame: Int?

        while !Task.isCancelled {
            if let requested = requestedFrame, requested != frame {
                frame = requested
                shownAt = clock.now
            } else if reportedFrame != frame, clock.now - shownAt >= Self.settleTime {
                reportedFrame = frame
                try? Data(String(frame).utf8).write(to: readyURL, options: .atomic)
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    private var requestedFrame: Int? {
        guard let text = try? String(contentsOf: requestURL, encoding: .utf8) else { return nil }
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
