//
//  FocusMediaPlayer.swift
//  touchtime
//
//  The music in Focus Time: the pill at the bottom that shows what's playing,
//  and the alert for when there's no access to it.
//

import MusicKit
import SwiftUI

/// What's playing, in a pill of Liquid Glass with the measures of the Music
/// app's mini player.
struct FocusMediaPlayer: View {
    let media: FocusMedia

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    private var item: MediaPlayback.Item? {
        media.playback?.item
    }

    private var isPlaying: Bool {
        media.playback?.isPlaying == true
    }

    /// Tells one song from the next. Its cover doesn't: that can come in later.
    private var song: [String?] {
        [item?.title, item?.artist]
    }

    private var title: String {
        if let item { return item.title }
        if isPlaying { return "Apple Music" }
        // Nothing yet while it isn't known
        return media.playback == nil ? "" : String(localized: "Not Playing")
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                openURL(FocusMedia.musicApp)
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        FocusMediaArtwork(artwork: item?.artwork)
                            .id(song)
                            .transition(reduceMotion ? .opacity : AnyTransition(CoverTurn(isOpaque: item?.artwork != nil)))
                    }

                    ZStack {
                        VStack(alignment: .leading, spacing: 0) {
                            MarqueeText(title, alignment: .leading)
                                .font(.system(size: 13, weight: .medium))
                            if let artist = item?.artist, !artist.isEmpty {
                                MarqueeText(artist, alignment: .leading)
                                    .font(.system(size: 12))
                            }
                        }
                        .lineLimit(1)
                        // All the room there is, whatever the names: the last
                        // ones would jump to where the next ones are otherwise
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        // As one, or they won't fade while the glass is touched
                        .compositingGroup()
                        .id(song)
                        .transition(reduceMotion ? .opacity : AnyTransition(NamesSlide()))
                    }
                }
                .animation(.spring(duration: 0.8, bounce: 0.2), value: song)
                .padding(.leading, 16)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }

            control(isPlaying ? "pause.fill" : "play.fill") {
                media.playOrPause()
            }
            .accessibilityLabel(isPlaying ? String(localized: "Pause") : String(localized: "Play"))

            control("forward.fill") {
                media.skip()
            }
            .accessibilityLabel(String(localized: "Next Track"))
            .disabled(item == nil)
        }
        // Once it's known what's playing, that's just there: no song has changed
        .id(media.playback == nil)
        .buttonStyle(.plain)
        .padding(.trailing, 10)
        .frame(maxWidth: 400)
        .frame(height: 48)
        .glassEffect(.regular.interactive(), in: .capsule)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await media.follow()
        }
    }

    private func control(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            if hapticEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
        }
    }
}

/// The cover of what's playing, or a note in its place.
private struct FocusMediaArtwork: View {
    let artwork: Artwork?

    static let shape = RoundedRectangle(cornerRadius: 6)
    private static let size: CGFloat = 30

    var body: some View {
        ZStack {
            // Not `quaternary` and `secondary`: on glass they're made of what's
            // behind them, and only come out in part while this turns over.
            // Opaque where there's a cover, even before that has loaded: see
            // `CoverTurn`
            Rectangle()
                .fill(artwork == nil ? .white.opacity(0.1) : Color(white: 0.25))
            Image(systemName: "music.note")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.45))

            if let artwork {
                ArtworkImage(artwork, width: Self.size, height: Self.size)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(Self.shape)
        .accessibilityHidden(true)
    }
}

/// A cover turning over to the next one, which is on the back of it, just as
/// in the Dynamic Island: the next one is bright and out of focus at first, and
/// only gets sharp once it's in front.
private struct CoverTurn: Transition {
    /// Whether nothing shows through the cover. Its edges then stay sharp in
    /// the blur, which makes anything else solid white.
    let isOpaque: Bool

    private static let turn = Animation.spring(duration: 0.82, bounce: 0.36)

    func body(content: Content, phase: TransitionPhase) -> some View {
        // Each animation is for what's above it. `animation(_:body:)` won't do:
        // in a transition it leaves `CoverSide` stuck halfway
        content
            .blur(radius: phase.isIdentity ? 0 : 6, opaque: isOpaque)
            .animation(phase.isIdentity ? .linear(duration: 0.6).delay(0.15) : Self.turn, value: phase)
            // The blur fills the corners
            .clipShape(FocusMediaArtwork.shape)
            .brightness(phase == .willAppear ? 0.36 : 0)
            .animation(.linear(duration: 0.4).delay(0.15), value: phase)
            .modifier(CoverSide(turn: phase.value))
            .animation(Self.turn, value: phase)
    }
}

/// One side of a cover that turns over. It only shows while it's in front.
private struct CoverSide: ViewModifier, Animatable {
    /// How far it's turned away, in half turns: in front at 0, and at the back
    /// at -1 and at 1.
    var turn: Double

    var animatableData: Double {
        get { turn }
        set { turn = newValue }
    }

    func body(content: Content) -> some View {
        content
            // Without perspective, for it to stay a rectangle that only gets
            // narrower
            .rotation3DEffect(.degrees(-180 * turn), axis: (x: 0, y: 1, z: 0), perspective: 0)
            .opacity(abs(turn) < 0.5 ? 1 : 0)
    }
}

/// The names of a song and its artist sliding off to the left in a blur, and
/// the next ones in from the right.
private struct NamesSlide: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .blur(radius: phase.isIdentity ? 0 : 8)
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(x: -40 * phase.value)
    }
}

extension View {
    /// Tells the user when the music can't be shown for want of access.
    func focusMediaAlert(_ media: FocusMedia) -> some View {
        @Bindable var media = media
        return alert(String(localized: "Apple Music Access Needed"), isPresented: $media.showsAccessAlert) {
            Button(String(localized: "Cancel"), role: .cancel) { }
            Button(String(localized: "Go to Settings")) {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settingsURL)
                }
            }
        } message: {
            Text("Allow Apple Music access in Settings to show and control what's playing.")
        }
    }
}
