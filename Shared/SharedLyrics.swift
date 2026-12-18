import Foundation

/// One timed line of synced (LRC) lyrics.
struct LyricLine: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let time: TimeInterval
    let text: String
}

/// Lyrics for the current track, written by the host app for the large Spotify widget.
/// The widget turns the lines plus the playback anchor into one timeline entry per line,
/// so it advances on its own; the host rewrites this only on track, play-state or seek changes.
struct SharedLyrics: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable { case loading, synced, plain, notFound }

    var trackID: String
    var status: Status
    var lines: [LyricLine]          // synced lines, or plain lines with time 0
    var anchorPosition: TimeInterval // playback position at anchorDate
    var anchorDate: Date
    var isPlaying: Bool

    /// Lines are shown slightly early so a line appears as it starts being sung.
    static let leadTime: TimeInterval = 0.35

    /// The wall-clock time a line becomes current (only meaningful while playing).
    func date(for line: LyricLine) -> Date {
        anchorDate.addingTimeInterval(line.time - Self.leadTime - anchorPosition)
    }

    func index(at date: Date) -> Int {
        // A small tolerance so the line whose start time *is* `date` counts as current
        // (floating-point round-trips through date(for:) can land a hair before it).
        let pos = anchorPosition + (isPlaying ? date.timeIntervalSince(anchorDate) : 0) + Self.leadTime + 0.05
        return lines.lastIndex { $0.time <= pos } ?? -1
    }

    static func load() -> SharedLyrics? {
        guard let data = try? Data(contentsOf: AppGroup.lyricsURL) else { return nil }
        return try? JSONDecoder.shared.decode(SharedLyrics.self, from: data)
    }

    func save() throws {
        try JSONEncoder.shared.encode(self).write(to: AppGroup.lyricsURL, options: .atomic)
    }

    static func clear() { try? FileManager.default.removeItem(at: AppGroup.lyricsURL) }
}
