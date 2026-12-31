//
//  ShareAsImageView.swift
//  touchtime
//
//  Created on 06/09/2026.
//

import SwiftUI
import UIKit
import CoreHaptics
import Photos
import PhotosUI
import UniformTypeIdentifiers

/// Frame of a share image. The width is fixed so the card keeps the
/// same size in every ratio; only the backdrop around it grows or
/// shrinks. The raw value doubles as the button label.
/// Listed tallest first, so each tap on the button makes the frame
/// squarer, until it starts over at the tallest.
enum ShareAspectRatio: String, CaseIterable {
    case nineBySixteen = "9:16"
    case twoByThree = "2:3"
    case threeByFour = "3:4"
    case oneByOne = "1:1"

    /// Point size of the rendered view; the image is 3x this.
    var size: CGSize {
        switch self {
        case .nineBySixteen: CGSize(width: 360, height: 640)
        case .twoByThree: CGSize(width: 360, height: 540)
        case .threeByFour: CGSize(width: 360, height: 480)
        case .oneByOne: CGSize(width: 360, height: 360)
        }
    }

    /// Proportions of the frame, for drawing it as an icon.
    var widthOverHeight: CGFloat {
        size.width / size.height
    }

    /// The frame a tap on the button moves on to: the next one down the
    /// list, and the first after the last.
    var next: ShareAspectRatio {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? all.startIndex
        return all[(index + 1) % all.count]
    }
}

/// Full-screen share-as-image view for a card (a countdown or a city):
/// the share card centred as a preview, with Aspect Ratio
/// (9:16 / 2:3 / 3:4 / 1:1), Share (system share sheet) and Save (to
/// Photos) as glass buttons underneath.
///
/// The preview is the live share card rather than a rendered bitmap, so
/// changing ratio only resizes the frame around an unchanged backdrop and
/// card instead of swapping one snapshot for another. Saving and sharing
/// render the same card through ImageRenderer.
///
/// A card that can sit on a photo also gets a photo button in the
/// toolbar, which picks one from the library to take the place of the
/// card's own backdrop. The photo is framed right in the preview, dragged
/// to move it and pinched to zoom it, and the button deletes it for as
/// long as there is one. Meanwhile the camera's filter button joins the
/// buttons underneath, to see the photo through one of the camera's
/// filters.
struct ShareAsImageView<Card: View>: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    /// Last picked frame, remembered across shares.
    @AppStorage("shareAspectRatio") private var aspectRatio: ShareAspectRatio = .nineBySixteen

    /// Title of the share sheet preview.
    let title: String
    /// The card at its export size for a frame, that frame rounded by the
    /// given corner radius; the preview scales this down. On the photo
    /// added here, if there is one.
    let card: (_ aspectRatio: ShareAspectRatio, _ frameCornerRadius: CGFloat, _ photo: SharePhoto?) -> Card
    /// The card for a frame, rendered into the image that gets saved or
    /// shared.
    let render: (_ aspectRatio: ShareAspectRatio, _ photo: SharePhoto?) -> UIImage
    /// Whether the card can sit on a photo, which is what puts the photo
    /// button in the toolbar.
    private let takesPhoto: Bool

    /// The photo added to sit behind the card; it lasts as long as this
    /// screen.
    @State private var photo: SharePhoto?
    @State private var showPhotoPicker = false
    @State private var photoPickerItem: PhotosPickerItem?
    /// The picked photo on its way in. One kept in iCloud takes a while,
    /// long enough to pick another; an earlier pick arriving late must not
    /// take the later one's place.
    @State private var photoLoading: Task<Void, Never>?
    /// Whether the photo reaching an end of its zoom taps. It does once,
    /// and again only after the zoom has come clear of that end: fingers
    /// held at it drift off and back on.
    @State private var zoomEndTaps = true

    /// Flips the Save arrow to a checkmark for a moment after saving.
    @State private var didSave = false
    @State private var showPhotoAccessAlert = false
    /// Drives the card's bounce-in on appear.
    @State private var animateCard = false
    /// Plays the entrance pattern; kept for the view's lifetime and
    /// stopped on disappear.
    @State private var hapticEngine: CHHapticEngine?

    // Computed rather than stored: generic types can't hold static storage.
    private static var buttonSize: CGFloat { 48 }
    private static var previewCornerRadius: CGFloat { 28 }
    private static var previewOutlineWidth: CGFloat { 1 }
    /// Space kept clear on each side of the preview, between it and the
    /// edges of the area it is centred in.
    private static var previewMargins: CGSize { CGSize(width: 32, height: 16) }
    /// Tallest side of the ratio icon; every frame here is portrait or
    /// square, so the width is what varies.
    private static var ratioIconHeight: CGFloat { 16 }
    /// How far the photo's zoom has to come from an end of its range, as a
    /// factor, for reaching that end to tap again.
    private static var zoomEndClearance: CGFloat { 1.05 }

    /// For a card that only ever sits on its own backdrop.
    init(
        title: String,
        @ViewBuilder card: @escaping (_ aspectRatio: ShareAspectRatio, _ frameCornerRadius: CGFloat) -> Card,
        render: @escaping (_ aspectRatio: ShareAspectRatio) -> UIImage
    ) {
        self.title = title
        self.card = { aspectRatio, frameCornerRadius, _ in card(aspectRatio, frameCornerRadius) }
        self.render = { aspectRatio, _ in render(aspectRatio) }
        takesPhoto = false
    }

    /// For a card that can sit on a photo from the library instead: `card`
    /// and `render` are handed the one added on this screen, nil for as
    /// long as there is none.
    init(
        title: String,
        @ViewBuilder card: @escaping (_ aspectRatio: ShareAspectRatio, _ frameCornerRadius: CGFloat, _ photo: SharePhoto?) -> Card,
        render: @escaping (_ aspectRatio: ShareAspectRatio, _ photo: SharePhoto?) -> UIImage
    ) {
        self.title = title
        self.card = card
        self.render = render
        takesPhoto = true
    }

    var body: some View {
        NavigationStack {
            // The card is laid out at its export size and scaled down to
            // fit, so every ratio shows the same card at the same
            // proportions as the file that gets saved.
            GeometryReader { viewport in
                let frame = aspectRatio.size
                let scale = previewScale(for: frame, in: viewport.size)
                // Rounded by the card's own crop, before scaling, so the
                // corners track the frame exactly while it animates.
                card(aspectRatio, Self.previewCornerRadius / scale, photo)
                    .environment(\.sharePhotoCrosshairLineWidth, Self.previewOutlineWidth / scale)
                    .overlay {
                        previewShape(scale: scale)
                            .strokeBorder(
                                .white.opacity(0.1),
                                lineWidth: Self.previewOutlineWidth / scale
                            )
                            .blendMode(.plusLighter)
                    }
                    .scaleEffect(scale)
                    .frame(width: frame.width * scale, height: frame.height * scale)
                    .frame(width: viewport.size.width, height: viewport.size.height)
                    // The photo is framed from anywhere between the bars,
                    // the card and the space around the preview included:
                    // a finger of a pinch soon lands outside a short frame.
                    .contentShape(Rectangle())
                    .gesture(
                        SharePhotoFramingGesture(isEnabled: photo != nil) { change, location in
                            framePhoto(change, around: location, frame: frame, scale: scale, viewport: viewport.size)
                        } onZooming: { isZooming in
                            photo?.isZooming = isZooming
                        }
                    )
            }
            .animation(.spring(duration: 0.25), value: aspectRatio)
            .scaleEffect(animateCard ? 1.0 : 0.5)
            .opacity(animateCard ? 1.0 : 0.0)
            // Stays in the tree at radius 0 once the bounce-in has
            // settled: SwiftUI emits no Core Animation filter for a
            // zero-radius blur, so it costs nothing afterwards. Swapping
            // the modifier out instead (an `if` around it) changes the
            // identity of everything below and rebuilds the card in a
            // single frame, which showed as a hitch at the end of the
            // entrance.
            .blur(radius: animateCard ? 0 : 20)
            .offset(y: animateCard ? 0 : 100)
            .onAppear {
                guard !animateCard else { return }
                withAnimation(.spring(duration: 0.50)) {
                    animateCard = true
                }
                playEntranceHaptic()
            }
            .onDisappear {
                hapticEngine?.stop()
                hapticEngine = nil
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actionButtons
                    .padding(.bottom, 8)
            }
            .navigationTitle(String(localized: "Share as Image"))
            .navigationBarTitleDisplayMode(.inline)
            .modifier(ShareAsImageTitleItem(photo: photo))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        triggerHaptic()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }

                if takesPhoto {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            if photo == nil {
                                triggerHaptic()
                                showPhotoPicker = true
                            } else {
                                removePhoto()
                            }
                        } label: {
                            Image(systemName: photo == nil ? "photo" : "trash")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .accessibilityLabel(String(localized: "Delete"), isEnabled: photo != nil)
                    }
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoPickerItem, matching: .images)
            .onChange(of: photoPickerItem) { _, item in
                guard let item else { return }
                // Cleared at once, so picking the same photo again counts
                photoPickerItem = nil
                addPhoto(from: item)
            }
            .alert(String(localized: "Photo Access Needed"), isPresented: $showPhotoAccessAlert) {
                Button(String(localized: "Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "Allow photo library access in Settings to save images."))
            }
        }
    }

    /// Aspect ratio (a capsule showing the current ratio, the way a
    /// camera zoom button shows its factor, and like one moving on to the
    /// next with each tap), the photo's filter while there is a photo,
    /// share, then save as the tinted primary action.
    ///
    /// No GlassEffectContainer here: the buttons never merge.
    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                select(aspectRatio.next)
            } label: {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3.0, style: .continuous)
                        .stroke(lineWidth: 2.0)
                        .frame(
                            width: Self.ratioIconHeight * aspectRatio.widthOverHeight,
                            height: Self.ratioIconHeight
                        )
                        .frame(width: Self.ratioIconHeight)

                    Text(aspectRatio.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        // Rolls one way as the frame gets squarer, and back
                        // the other way as it starts over at the tallest.
                        .contentTransition(.numericText(value: aspectRatio.widthOverHeight))
                }
                .animation(.spring(), value: aspectRatio)
                .frame(width: 85, height: Self.buttonSize)
            }
            .buttonStyle(GlassActionButtonStyle(shape: Capsule(style: .continuous)))
            .accessibilityLabel(String(localized: "Aspect Ratio"))
            .accessibilityValue(aspectRatio.rawValue)

            if let photo {
                Menu {
                    SharePhotoFilterButtons(photo: photo, onSelectFilter: selectFilter)
                } label: {
                    Image(systemName: "camera.filters")
                        .frame(width: Self.buttonSize, height: Self.buttonSize)
                }
                // In the camera menu's order, rather than flipped to put
                // the first filter nearest the button.
                .menuOrder(.fixed)
                .buttonStyle(GlassActionButtonStyle(shape: Circle()))
                .transition(.scale.combined(with: .opacity))
            }

            ShareLink(
                item: LazyCardImage { render(aspectRatio, photo) },
                preview: SharePreview(title)
            ) {
                Image(systemName: "square.and.arrow.up")
                    .frame(width: Self.buttonSize, height: Self.buttonSize)
            }
            .buttonStyle(GlassActionButtonStyle(shape: Circle()))

            Button {
                saveToPhotos()
            } label: {
                Image(systemName: didSave ? "checkmark" : "arrow.down.to.line.compact")
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.black)
                    .frame(width: Self.buttonSize, height: Self.buttonSize)
            }
            .buttonStyle(GlassActionButtonStyle(shape: Circle(), tint: .white))
        }
        .font(.title3.weight(.medium))
        .foregroundStyle(.primary)
    }

    /// The preview's rounded frame, for the outline; divided by the
    /// preview scale so the radius and outline land at their on-screen
    /// sizes once the card is scaled down.
    private func previewShape(scale: CGFloat) -> RoundedRectangle {
        RoundedRectangle(
            cornerRadius: Self.previewCornerRadius / scale,
            style: .continuous
        )
    }

    /// Scale that fits the card's export frame into the viewport, clear of
    /// its edges by the preview's margins.
    private func previewScale(for frame: CGSize, in viewport: CGSize) -> CGFloat {
        let available = CGSize(
            width: viewport.width - 2 * Self.previewMargins.width,
            height: viewport.height - 2 * Self.previewMargins.height
        )
        guard available.width > 0, available.height > 0, frame.width > 0, frame.height > 0 else {
            return 1
        }
        return min(available.width / frame.width, available.height / frame.height)
    }

    private func select(_ ratio: ShareAspectRatio) {
        triggerHaptic()
        aspectRatio = ratio
    }

    /// Puts the picked photo behind the card, just covering the frame. It
    /// is decoded off the main actor: a full size original takes long
    /// enough to drop frames.
    private func addPhoto(from item: PhotosPickerItem) {
        photoLoading?.cancel()
        photoLoading = Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = await Task.detached(priority: .userInitiated, operation: {
                      SharePhoto.image(from: data)
                  }).value,
                  !Task.isCancelled else { return }
            triggerHaptic()
            withAnimation(.spring()) {
                photo = SharePhoto(image: image)
            }
        }
    }

    /// Takes the photo away; the card goes back onto its own backdrop.
    private func removePhoto() {
        triggerHaptic()
        withAnimation(.spring()) {
            photo = nil
        }
    }

    private func selectFilter(_ filter: CameraPreviewFilter) {
        guard let photo, photo.filter != filter else { return }
        triggerHaptic()
        withAnimation(.spring()) {
            photo.filter = filter
        }
    }

    /// Moves the photo with the fingers on it and zooms it as they spread,
    /// around their middle, so it stays under each of them. `location` is
    /// that middle in `viewport`, the area the gesture covers, where the
    /// preview shows the card's `frame` in the middle at `scale`; these
    /// turn distances and places on screen into the card's.
    private func framePhoto(
        _ change: SharePhotoFramingRecognizer.Change,
        around location: CGPoint,
        frame: CGSize,
        scale: CGFloat,
        viewport: CGSize
    ) {
        guard let photo else { return }
        let layout = SharePhotoLayout(frame: frame, photoSize: photo.image.size)
        let zoom = layout.resolved(photo.framing).zoom
        let framing = layout.zoomed(
            layout.panned(
                photo.framing,
                by: CGSize(width: change.translation.width / scale, height: change.translation.height / scale)
            ),
            by: change.magnification,
            around: CGPoint(
                x: frame.width / 2 + (location.x - viewport.width / 2) / scale,
                y: frame.height / 2 + (location.y - viewport.height / 2) / scale
            )
        )
        photo.framing = framing

        // Reaching either end of the zoom taps once, like a detent;
        // pinching on against it stays quiet.
        let zoomRange = SharePhotoLayout.zoomRange
        if framing.zoom == zoomRange.lowerBound || framing.zoom == zoomRange.upperBound {
            if framing.zoom != zoom && zoomEndTaps {
                triggerHaptic()
            }
            zoomEndTaps = false
        } else if framing.zoom > zoomRange.lowerBound * Self.zoomEndClearance,
                  framing.zoom < zoomRange.upperBound / Self.zoomEndClearance {
            zoomEndTaps = true
        }
    }

    /// Saves the card as a PNG into the photo library, asking for
    /// add-only access first; a denied request points at Settings.
    private func saveToPhotos() {
        triggerHaptic()
        guard !didSave else { return }
        let image = render(aspectRatio, photo)
        Task { @MainActor in
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showPhotoAccessAlert = true
                return
            }
            guard let data = image.pngData() else { return }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: data, options: nil)
                }
            } catch {
                return
            }

            if hapticEnabled {
                let notificationFeedback = UINotificationFeedbackGenerator()
                notificationFeedback.prepare()
                notificationFeedback.notificationOccurred(.success)
            }
            withAnimation(.spring()) {
                didSave = true
            }
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.spring()) {
                didSave = false
            }
        }
    }

    private func triggerHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }

    /// Plays the entrance pattern in step with the card's bounce-in.
    ///
    /// The engine starts asynchronously so the presentation never waits
    /// on it; a failure anywhere just means a silent entrance.
    private func playEntranceHaptic() {
        guard hapticEnabled, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        Task { @MainActor in
            do {
                let engine = try CHHapticEngine()
                engine.playsHapticsOnly = true
                hapticEngine = engine
                try await engine.start()
                let player = try engine.makePlayer(with: Self.entrancePattern())
                try player.start(atTime: CHHapticTimeImmediate)
            } catch {
                hapticEngine = nil
            }
        }
    }

    /// The card's entrance as felt: a soft swell that follows the spring,
    /// then a light tap as the card lands.
    ///
    /// The bounce-in is a 0.5 s spring without bounce, so the card moves
    /// fastest about 80 ms in (duration / 2π) and is nine tenths of the
    /// way there by 0.3 s. The swell's intensity tracks that motion,
    /// peaking early and fading over the rest of the spring; the tap
    /// marks the moment the card reads as in place.
    private static func entrancePattern() throws -> CHHapticPattern {
        let swell = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.75),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.25),
            ],
            relativeTime: 0,
            duration: 0.50
        )
        let swellIntensity = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                .init(relativeTime: 0, value: 0),
                .init(relativeTime: 0.10, value: 0.50),
                .init(relativeTime: 0.50, value: 0),
            ],
            relativeTime: 0
        )
        let landing = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.5),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
            ],
            relativeTime: 0.25
        )
        return try CHHapticPattern(events: [swell, landing], parameterCurves: [swellIntensity])
    }
}

/// Puts the share screen's title in the bar as a view, so the photo's zoom
/// can stand in for it and roll its digits.
private struct ShareAsImageTitleItem: ViewModifier {
    @Environment(\.self) private var environment
    /// The photo behind the card, nil if there is none.
    let photo: SharePhoto?

    /// Next to a vertical bar (iPhone Duo) the system puts titles at the
    /// leading edge, but one that is a view in the middle. The browser role
    /// brings that to the leading edge too, and unlike the editor role adds
    /// no back button.
    private var isLeading: Bool {
        if #available(iOS 27.1, *) {
            return environment.toolbarVerticalEdge != nil
        }
        return false
    }

    func body(content: Content) -> some View {
        content
            .toolbarRole(isLeading ? .browser : .automatic)
            .toolbar {
                ToolbarItem(placement: .title) {
                    ShareAsImageTitle(photo: photo, isLeading: isLeading)
                }
            }
    }
}

/// Title of the share screen. While the photo is pinched, its zoom stands
/// in for the title ("1.5×"), the way it does for the cover photo's Crop
/// title; 1× is the photo just covering the frame.
///
/// A view of its own because it reads the photo's framing: were the screen
/// to read it, every movement of the photo would redraw the card as well.
private struct ShareAsImageTitle: View {
    /// The photo behind the card, nil if there is none.
    let photo: SharePhoto?
    /// Whether it goes at the leading edge of the bar, not in the middle.
    let isLeading: Bool

    private var title: String {
        String(localized: "Share as Image")
    }

    private var zoomTitle: String? {
        guard let photo, photo.isZooming else { return nil }
        return Double(photo.framing.zoom).formatted(.number.precision(.fractionLength(1))) + "×"
    }

    var body: some View {
        // The title keeps its room while the much shorter zoom stands in
        // for it: the bar centres its title anew the moment that changes
        // width, throwing the text sideways before it has rolled over.
        Text(title)
            .hidden()
            .overlay(alignment: isLeading ? .leading : .center) {
                Text(zoomTitle ?? title)
                    .contentTransition(.numericText(value: Double(photo?.framing.zoom ?? 1)))
                    .animation(.spring(), value: zoomTitle)
            }
            .font(.headline)
    }
}

/// The camera's filters for the photo, the one it is seen through checked.
///
/// A view of its own, as the title is: were the screen to read the filter,
/// picking one would redraw all of the card rather than just the photo.
private struct SharePhotoFilterButtons: View {
    let photo: SharePhoto
    let onSelectFilter: (CameraPreviewFilter) -> Void

    var body: some View {
        CameraFilterButtons(filter: photo.filter, onSelectFilter: onSelectFilter)
    }
}

/// Glass for the controls of the action row, in their own shape:
/// neutral, or tinted for the primary action.
private struct GlassActionButtonStyle<S: Shape>: ButtonStyle {
    let shape: S
    /// Tint for the primary action; nil keeps the neutral glass.
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .glassEffect(glass, in: shape)
            .contentShape(shape)
    }

    private var glass: Glass {
        guard let tint else { return .regular.interactive() }
        return .regular.tint(tint).interactive()
    }
}

// MARK: - Lazy Card Image (deferred rendering for ShareLink)
struct LazyCardImage: Transferable {
    let render: () -> UIImage
    
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { lazy in
            let image = lazy.render()
            guard let data = image.pngData() else {
                throw CocoaError(.fileWriteUnknown)
            }
            return data
        }
    }
}
