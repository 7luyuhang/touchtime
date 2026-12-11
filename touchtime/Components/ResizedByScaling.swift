//
//  ResizedByScaling.swift
//  touchtime
//

import SwiftUI

/// A square of content that, resized, scales what it has already drawn
/// instead of laying it out again, and eases over to content drawn at the new
/// size once the resize is over.
///
/// A resize the system animates itself, as when iPhone Duo is folded or opened
/// flat or the iPhone is turned, stretches each layer from the old layout to
/// the new one while what the layer shows is already drawn for the new one: a
/// shape shows at its new size from where its layer's corner was, and glass
/// takes its new corner radius at once. A scale goes through the same
/// animation intact.
struct ResizedByScaling<Content: View>: View {
    let size: CGFloat
    /// The content for a square of the given side
    let content: (CGFloat) -> Content

    /// The size the content is drawn at, trailing `size` after a resize
    @State private var drawnSize: CGFloat

    init(size: CGFloat, @ViewBuilder content: @escaping (CGFloat) -> Content) {
        self.size = size
        self.content = content
        _drawnSize = State(initialValue: size)
    }

    var body: some View {
        ScaledContent(
            drawnSize: drawnSize > 0 ? drawnSize : size,
            size: size,
            content: content
        )
        .task(id: size) {
            guard drawnSize != size else { return }
            // With nothing drawn there's nothing to keep scaling
            if drawnSize > 0 {
                // Past the end of the system's animation, which would stretch
                // the redrawn content as well
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            withAnimation(.easeInOut(duration: 0.3)) {
                drawnSize = size
            }
        }
    }
}

/// Content drawn at one size and scaled to another. Animating the drawn size
/// redraws the content at every size on the way, with the scale making up the
/// difference, so the content keeps its place on screen.
private struct ScaledContent<Content: View>: View, Animatable {
    var drawnSize: CGFloat
    let size: CGFloat
    let content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { drawnSize }
        set { drawnSize = newValue }
    }

    var body: some View {
        ZStack {
            content(drawnSize)
        }
        .frame(width: drawnSize, height: drawnSize)
        .scaleEffect(drawnSize > 0 ? size / drawnSize : 1)
        .frame(width: size, height: size)
    }
}
