//
//  SimulatorMusic.swift
//  touchtime
//
//  Songs to try the music in Focus Time with. The simulator has no Music app,
//  so there these stand in for what it plays. They aren't in the app on a
//  device, and their covers aren't in the project: they're loaded from Apple
//  Music.
//

#if targetEnvironment(simulator)

import Combine
import Foundation
import MusicKit

/// Goes through the test songs, over and over, without a sound. It stands in
/// for MusicKit's `SystemMusicPlayer`, as far as `FocusMedia` uses that.
final class SimulatorMusicPlayer {
    static let shared = SimulatorMusicPlayer()

    final class State: ObservableObject {
        @Published fileprivate(set) var playbackStatus = MusicPlayer.PlaybackStatus.playing
    }

    final class Queue: ObservableObject {
        @Published fileprivate(set) var currentEntry: MusicPlayer.Queue.Entry?
    }

    let state = State()
    let queue = Queue()

    /// How many seconds a song goes on for. Not many, to see it change.
    private static let length = 20

    private var index = 0
    /// How many of its seconds have been played.
    private var played = 0

    private init() {
        queue.currentEntry = TestSong.all[index].entry
        Task {
            while true {
                try? await Task.sleep(for: .seconds(1))
                guard state.playbackStatus == .playing else { continue }
                played += 1
                if played == Self.length {
                    next()
                }
            }
        }
        Task {
            // Into the cache, for no cover to come in later than its song
            for song in TestSong.all {
                _ = try? await URLSession.shared.data(from: song.cover)
            }
        }
    }

    func play() async throws {
        state.playbackStatus = .playing
    }

    func pause() {
        state.playbackStatus = .paused
    }

    func skipToNextEntry() async throws {
        next()
    }

    private func next() {
        index = (index + 1) % TestSong.all.count
        queue.currentEntry = TestSong.all[index].entry
        played = 0
    }
}

/// A song on Apple Music: its names, and where its cover is there.
private struct TestSong {
    let title: String
    let artist: String
    let cover: URL

    private init(_ title: String, _ artist: String, cover: String) {
        self.title = title
        self.artist = artist
        // In as many pixels as the player shows it
        self.cover = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/\(cover)/90x90bb.jpg")!
    }

    static let all = [
        TestSong("Let It Happen", "Tame Impala", cover: "Music115/v4/a8/2e/b4/a82eb490-f30a-a321-461a-0383c88fec95/15UMGIM23316.rgb.jpg"),
        TestSong("Dreams", "Fleetwood Mac", cover: "Music124/v4/4d/13/ba/4d13bac3-d3d5-7581-2c74-034219eadf2b/081227970949.jpg"),
        TestSong("晴天", "周杰倫", cover: "Music115/v4/45/8a/e4/458ae484-dc8b-5683-ce04-8d2948346462/JAY.jpg"),
        TestSong("夜に駆ける", "YOASOBI", cover: "Music115/v4/fe/58/79/fe58795c-1628-230a-9ffe-300c04b6627c/194491717186.jpg"),
        // More artists than the player has room for
        TestSong(
            "Get Lucky",
            "Daft Punk, Pharrell Williams & Nile Rodgers",
            cover: "Music115/v4/e8/43/5f/e8435ffa-b6b9-b171-40ab-4ff3959ab661/886443919266.jpg"
        ),
        TestSong("밤편지", "아이유", cover: "Music114/v4/dc/12/fe/dc12fe03-172b-a843-0d96-12819fa05b6c/cover-.jpg"),
        // A longer title than it has room for
        TestSong(
            "孤勇者 (《英雄聯盟:雙城之戰》動畫劇集中文主題曲)",
            "陳奕迅",
            cover: "Music126/v4/2f/fd/80/2ffd80da-797f-2a9f-f7c1-9c7f34c802f0/21UM1IM38495.rgb.jpg"
        )
    ]

    /// The song as the Music app would have it. It goes through JSON, as
    /// MusicKit makes songs out of nothing else.
    var entry: MusicPlayer.Queue.Entry? {
        let json: [String: Any] = [
            "id": title,
            "type": "songs",
            "attributes": ["name": title, "artistName": artist, "artwork": ["url": cover.absoluteString]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let song = try? JSONDecoder().decode(Song.self, from: data)
        else { return nil }
        return MusicPlayer.Queue.Entry(song)
    }
}

#endif
