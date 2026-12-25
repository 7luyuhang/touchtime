//
//  FocusMedia.swift
//  touchtime
//
//  The music in Focus Time: what's playing in the Music app, and the commands
//  to play, pause and skip there. The sound stays with that app.
//

import Combine
import MusicKit
import SwiftUI

/// What the Music app is playing.
struct MediaPlayback: Equatable {
    struct Item: Equatable {
        let title: String
        let artist: String
        let artwork: Artwork?
    }

    /// Nil with nothing on, or for what goes without a title.
    var item: Item?
    var isPlaying = false
}

/// Whether Focus Time is connected to the Music app, and what's playing there.
@Observable
final class FocusMedia {
    /// Shared, so Focus Time opens with what was last playing.
    static let shared = FocusMedia()

    /// Opens the Music app.
    static let musicApp = URL(string: "music://")!

    /// Kept for the next launch.
    private(set) var isConnected: Bool
    /// Nil until it's known.
    private(set) var playback: MediaPlayback?
    /// Whether the alert is up that asks for access to Apple Music.
    var showsAccessAlert = false

    /// Whether the last command has it play, and until when that holds
    /// whatever the Music app tells: right after a command, it may still tell
    /// what was before.
    @ObservationIgnored private var commanded: (isPlaying: Bool, end: Date)?
    @ObservationIgnored private var commandTask: Task<Void, Never>?
    @ObservationIgnored private var lookTask: Task<Void, Never>?

    /// The Music app on this iPhone, through MusicKit's player for it. The
    /// simulator has no Music app, so there it's test songs.
    #if targetEnvironment(simulator)
    private var player: SimulatorMusicPlayer { .shared }
    #else
    private var player: SystemMusicPlayer { .shared }
    #endif

    private static let serviceKey = "focusTimeMedia"
    private static let appleMusic = "appleMusic"

    private init() {
        isConnected = UserDefaults.standard.string(forKey: Self.serviceKey) == Self.appleMusic
    }

    // MARK: - Connecting

    /// Has the user allow it first, if they haven't yet.
    func connect() async {
        guard await MusicAuthorization.request() == .authorized else {
            showsAccessAlert = true
            return
        }
        // For the player to come in with the song
        playback = currentPlayback
        setConnected(true)
    }

    /// Only the Settings app can take the access back, so it's just not used.
    func disconnect() {
        setConnected(false)
    }

    private func setConnected(_ newValue: Bool) {
        commanded = nil
        UserDefaults.standard.set(newValue ? Self.appleMusic : nil, forKey: Self.serviceKey)
        withAnimation {
            isConnected = newValue
        }
    }

    // MARK: - What's playing

    private var currentPlayback: MediaPlayback {
        MediaPlayback(
            item: player.queue.currentEntry.map { entry in
                MediaPlayback.Item(title: entry.title, artist: entry.artist, artwork: entry.artwork)
            },
            isPlaying: player.state.playbackStatus == .playing
        )
    }

    /// Keeps `playback` up to date until it's cancelled: the Music app tells
    /// of changes, and it's looked at now and then besides.
    func follow() async {
        let changes = player.state.objectWillChange
            .merge(with: player.queue.objectWillChange)
            // It's told before the change is made
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.look() }
        defer { changes.cancel() }
        while !Task.isCancelled {
            look()
            try? await Task.sleep(for: .seconds(10))
        }
    }

    private func look() {
        guard isConnected else { return }
        guard MusicAuthorization.currentStatus == .authorized else {
            disconnect()
            return
        }
        var playback = currentPlayback
        if let commanded, commanded.end > .now {
            playback.isPlaying = commanded.isPlaying
        }
        self.playback = playback
    }

    // MARK: - Commands

    func playOrPause() {
        let plays = playback?.isPlaying != true
        if playback?.item != nil {
            // At once, whenever the Music app gets to it
            playback?.isPlaying = plays
            commanded = (plays, .now + 3)
        }
        send { [player] in
            guard plays else { return player.pause() }
            do {
                try await player.play()
            } catch {
                if player.queue.currentEntry == nil {
                    // It has to be picked there first
                    await UIApplication.shared.open(Self.musicApp)
                }
                throw error
            }
        }
    }

    func skip() {
        send { [player] in
            try await player.skipToNextEntry()
        }
    }

    /// Sends a command after those before it, and looks what has come of it.
    private func send(_ command: @escaping () async throws -> Void) {
        let last = commandTask
        let task = Task {
            await last?.value
            do {
                try await command()
            } catch {
                commanded = nil
            }
        }
        commandTask = task

        lookTask?.cancel()
        lookTask = Task {
            await task.value
            // It may take a moment to show
            for pause in [0, 0.5, 1, 2] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled else { return }
                look()
            }
        }
    }
}

private extension MusicPlayer.Queue.Entry {
    var artist: String {
        switch item {
        case .song(let song): song.artistName
        case .musicVideo(let video): video.artistName
        default: subtitle ?? ""
        }
    }
}
