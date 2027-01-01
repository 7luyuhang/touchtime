//
//  CountdownSpaceView.swift
//  touchtime
//
//  Created on 01/09/2026.
//

import SwiftUI
import UIKit

/// The Space page of a countdown: everything the user saved for the event
/// (notes and photos) laid out as a grid of square widget-style tiles, two
/// columns wide, or four on the unfolded iPhone Duo unless it is partially
/// open in landscape.
struct CountdownSpaceView: View {
    let countdownID: UUID
    /// Locked with Face ID and not unlocked since the countdown was opened,
    /// or since the app was last left: nothing saved in it shows.
    var isLocked = false
    /// Asks for Face ID again, from the locked page's Unlock button.
    var unlock: () -> Void = {}

    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @Environment(\.isWindowLandscape) private var isWindowLandscape

    /// Photo zoomed open from its card into the full-screen viewer.
    @State private var viewedImage: SpaceAttachment?
    /// Note zoomed open from its card into the editor.
    @State private var editedNote: SpaceAttachment?

    /// Pairs each card with the view that zooms out of it.
    @Namespace private var zoomNamespace

    /// Attachments mid-removal: their card shrinks, blurs and fades while
    /// still holding its slot, so the rest of the grid stays put until
    /// the card is gone.
    @State private var removingAttachmentIDs: Set<UUID> = []
    /// Wider than an iPhone: the unfolded iPhone Duo, either way up, which
    /// gets four columns instead of two.
    @State private var isWiderThanPhone = false
    /// Unless it is partially open in landscape, where the page takes one
    /// half: then it keeps to two.
    @State private var isHingePartiallyOpen = false

    private let spaceStore = CountdownSpaceStore.shared

    /// How long the context menu takes to settle back onto the card after
    /// "Confirm Remove"; the grid must not move before then.
    private static let contextMenuDismissDuration: TimeInterval = 0.35
    /// Length of the card's vanish animation.
    private static let vanishDuration: TimeInterval = 0.3
    /// The widest iPhone's width: a page wider than this is on the unfolded
    /// iPhone Duo.
    private static let maximumPhoneWidth: CGFloat = 440

    private var columns: [GridItem] {
        let usesFourColumns = isWiderThanPhone && !(isHingePartiallyOpen && isWindowLandscape)
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: usesFourColumns ? 4 : 2)
    }

    private var attachments: [SpaceAttachment] {
        spaceStore.attachments(for: countdownID)
    }

    var body: some View {
        Group {
            if isLocked {
                lockedState
                    .transition(.blurReplace)
            } else if attachments.isEmpty {
                // Blank State
                ContentUnavailableView {
                    Label(String(localized: "Empty Space"), systemImage: "sparkles.rectangle.stack")
                } description: {
                    Text(String(localized: "Keep notes and photos for this countdown."))
                }
                .transition(.blurReplace)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(attachments) { attachment in
                            gridTile(for: attachment)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .transition(.blurReplace)
            }
        }
        // No background of its own: the editor's pager lays one behind both
        // pages, so the Detail page's cover glow can fade across this one
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width > Self.maximumPhoneWidth
        } action: { isWider in
            isWiderThanPhone = isWider
        }
        .onHingePartiallyOpenChange { isPartiallyOpen in
            isHingePartiallyOpen = isPartiallyOpen
        }
        .fullScreenCover(item: $viewedImage) { attachment in
            SpaceImageViewer(attachment: attachment)
                .navigationTransition(.zoom(sourceID: attachment.id, in: zoomNamespace))
        }
        .fullScreenCover(item: $editedNote) { note in
            SpaceNoteEditor(text: note.text ?? "") { newText in
                updateNote(note, text: newText)
            }
            .navigationTransition(.zoom(sourceID: note.id, in: zoomNamespace))
        }
        // A photo or note left open would stay up in front of the lock.
        // The note editor saves its changes as it closes.
        .onChange(of: isLocked) { _, isLocked in
            guard isLocked else { return }
            viewedImage = nil
            editedNote = nil
        }
    }

    /// In place of the grid while the space is locked. Face ID comes up on
    /// its own when the page is reached; the button asks again after that
    /// was cancelled.
    private var lockedState: some View {
        ContentUnavailableView {
            Label(String(localized: "Space Locked"), systemImage: "lock.fill")
        } description: {
            if let biometry = SpaceLock.biometry {
                Text(String(format: String(localized: "Use %@ to see the notes and photos saved for this countdown."), biometry.name))
            }
        } actions: {
            Button {
                triggerHaptic()
                unlock()
            } label: {
                HStack(spacing: 8) {
                    if let biometry = SpaceLock.biometry {
                        Image(systemName: biometry.systemImage)
                            .imageScale(.large)
                    }
                    Text(String(localized: "Unlock"))
                }
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .glassEffect(.regular.interactive())
            }
            .buttonStyle(.plain)
        }
    }

    /// One grid cell: the square tile with its tap, long-press menu and
    /// the in-place vanish used while it is being removed.
    @ViewBuilder
    private func gridTile(for attachment: SpaceAttachment) -> some View {
        let isRemoving = removingAttachmentIDs.contains(attachment.id)
        SpaceAttachmentTile(attachment: attachment)
            .aspectRatio(1, contentMode: .fit)
            // The zoom transition grows out of this card and lands back on
            // it; clip the source to the card's corners so the morph starts
            // and ends rounded.
            .matchedTransitionSource(id: attachment.id, in: zoomNamespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            // Vanish in place: shrink towards the centre, blur and fade,
            // keeping the grid slot so nothing else moves yet.
            .scaleEffect(isRemoving ? 0.6 : 1)
            .blur(radius: isRemoving ? 12 : 0)
            .opacity(isRemoving ? 0 : 1)
            .allowsHitTesting(!isRemoving)
            // One shape for both hit testing and the context menu preview,
            // so the lifted card keeps the tile's corner radius instead of
            // snapping to the system default.
            .contentShape(
                [.interaction, .contextMenuPreview],
                RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .onTapGesture {
                open(attachment)
            }
            .contextMenu {
                contextMenuItems(for: attachment)
            }
            // By the time a card leaves the data it is already invisible,
            // so only insertions animate.
            .transition(AsymmetricTransition(insertion: .blurReplace, removal: .identity))
    }

    /// Tap: notes reopen in the editor, photos open full-size in the viewer.
    private func open(_ attachment: SpaceAttachment) {
        triggerHaptic()
        switch attachment.kind {
        case .text:
            editedNote = attachment
        case .image:
            viewedImage = attachment
        }
    }

    private func updateNote(_ note: SpaceAttachment, text: String) {
        withAnimation(.spring()) {
            spaceStore.updateText(text, of: note.id, for: countdownID)
        }
        triggerHaptic()
    }

    /// Long-press menu: removal behind a confirmation submenu, matching
    /// the countdown list.
    private func contextMenuItems(for attachment: SpaceAttachment) -> some View {
        Menu {
            Button(role: .destructive) {
                remove(attachment)
            } label: {
                Label(String(localized: "Confirm Remove"), systemImage: "checkmark.circle.badge.xmark")
            }
        } label: {
            Label(String(localized: "Remove"), systemImage: "minus.circle")
        }
    }

    /// Removal in three beats: let the context menu settle back onto the
    /// untouched grid, vanish the card in place, then drop it from the
    /// store so the remaining cards slide into the gap.
    private func remove(_ attachment: SpaceAttachment) {
        triggerHaptic()
        Task {
            try? await Task.sleep(for: .seconds(Self.contextMenuDismissDuration))
            withAnimation(.spring(duration: Self.vanishDuration)) {
                _ = removingAttachmentIDs.insert(attachment.id)
            }

            try? await Task.sleep(for: .seconds(Self.vanishDuration))
            withAnimation(.spring()) {
                spaceStore.remove(attachment.id, from: countdownID)
                removingAttachmentIDs.remove(attachment.id)
            }
        }
    }

    private func triggerHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }
}

private extension View {
    /// Whether the iPhone Duo is partially open, each time its hinge changes.
    @ViewBuilder
    func onHingePartiallyOpenChange(_ action: @escaping (Bool) -> Void) -> some View {
        if #available(iOS 27.1, *) {
            onHingeChange { _, newContext in
                action(newContext.hinge?.status == .partiallyOpen)
            }
        } else {
            self
        }
    }
}

/// One square widget-style tile in the space grid, coloured like a
/// grouped list row so it matches the Detail page's form sections.
private struct SpaceAttachmentTile: View {
    let attachment: SpaceAttachment

    var body: some View {
        ZStack {
            switch attachment.kind {
            case .text:
                textTile
            case .image:
                imageTile
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var textTile: some View {
        Text(attachment.text ?? "")
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .lineLimit(7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding()
            // A saved edit swaps the note's content: keyed on the text so
            // the old copy blurs out while the new one blurs in, while the
            // card itself (keyed on the attachment id) stays put.
            .transition(.blurReplace)
            .id(attachment.text)
    }

    private var imageTile: some View {
        Color.clear
            .overlay {
                if let image = tileImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
    }

    /// Decoded tile photos, memoised because the grid re-renders on every
    /// store change. Keyed by attachment id (the image data of a given
    /// attachment never changes) and wiped when it grows too large.
    private static var imageCache: [UUID: UIImage] = [:]

    private var tileImage: UIImage? {
        guard let data = attachment.imageData else { return nil }
        if let cached = Self.imageCache[attachment.id] {
            return cached
        }
        guard let image = UIImage(data: data) else { return nil }
        if Self.imageCache.count > 24 {
            Self.imageCache.removeAll()
        }
        Self.imageCache[attachment.id] = image
        return image
    }
}

/// Full-size viewer for photo attachments, titled with the day the photo
/// was saved.
private struct SpaceImageViewer: View {
    let attachment: SpaceAttachment

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage("hapticEnabled") private var hapticEnabled = true

    var body: some View {
        NavigationStack {
            Group {
                if let data = attachment.imageData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .padding(20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(attachment.createdAt.formatted(.dateTime.year().month().day().locale(locale)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        triggerHaptic()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }

    private func triggerHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }
}

/// Editor for writing a new note into the space (presented as a sheet
/// from the add menu) or editing an existing one (zoomed open from its
/// card). New notes are committed with the add button; edits are
/// committed on dismiss, like the countdown editor.
struct SpaceNoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hapticEnabled") private var hapticEnabled = true

    /// The note's current text when editing; nil when writing a new one.
    private let original: String?
    let onSave: (String) -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(text: String? = nil, onSave: @escaping (String) -> Void) {
        self.original = text
        self.onSave = onSave
        _text = State(initialValue: text ?? "")
    }

    private var isEditing: Bool {
        original != nil
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasChanges: Bool {
        trimmedText != original
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($isFocused)
                .font(.body)
                // Insets go on the scroll content, not the editor: padding
                // the editor itself would pull its frame out from under the
                // navigation bar and hard-clip text there instead of letting
                // it scroll beneath the bar.
                .contentMargins(.horizontal, 14, for: .scrollContent)
                .contentMargins(.top, 8, for: .scrollContent)
                .navigationTitle(String(localized: "Note"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            triggerHaptic()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                    }

                    if !isEditing {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(role: .confirm) {
                                triggerHaptic()
                                onSave(trimmedText)
                                dismiss()
                            } label: {
                                Image(systemName: "plus")
                                    .foregroundStyle(.white)
                            }
                            .disabled(trimmedText.isEmpty)
                        }
                    }
                }
                // Only a new note raises the keyboard on arrival; an existing
                // one opens readable, and a tap puts the cursor where editing
                // should start. Focusing while the sheet is still animating in
                // brings the keyboard up mid-transition (a bare keyboard frame
                // flashes and the sheet re-lays out around it), so wait for
                // the presentation to settle first.
                .task {
                    guard !isEditing else { return }
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    isFocused = true
                }
                .onDisappear {
                    // No explicit save button when editing: commit changes on
                    // dismiss. An emptied note keeps its previous text.
                    guard isEditing, hasChanges, !trimmedText.isEmpty else { return }
                    onSave(trimmedText)
                }
        }
        // For the new-note sheet: a single detent, since with the keyboard
        // up the editor needs the full height anyway, and it leaves the
        // sheet nothing to jump to. No effect on the zoomed full-screen
        // presentation used for editing.
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func triggerHaptic() {
        guard hapticEnabled else { return }
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.prepare()
        impactFeedback.impactOccurred()
    }
}

#Preview {
    CountdownSpaceView(countdownID: UUID())
        .background(Color(.systemGroupedBackground))
}
