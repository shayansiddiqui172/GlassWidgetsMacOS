import Foundation

enum PlayerState: String, Codable, Sendable {
    case playing, paused, stopped, notRunning
}

/// What the host app last saw in Spotify. Written to the App Group, read by the widget.
struct NowPlaying: Codable, Equatable, Sendable {
    var state: PlayerState
    var trackID: String
    var title: String
    var artist: String
    var album: String
    var artworkFile: String?
    var updated: Date

    static let notRunning = NowPlaying(state: .notRunning, trackID: "", title: "", artist: "",
                                       album: "", artworkFile: nil, updated: .distantPast)

    var hasTrack: Bool { state == .playing || state == .paused }

    /// Changes only when something the widget shows changes.
    var signature: String { "\(state.rawValue)|\(trackID)|\(artworkFile ?? "")" }

    static func load() -> NowPlaying? {
        guard let data = try? Data(contentsOf: AppGroup.nowPlayingURL) else { return nil }
        return try? JSONDecoder.shared.decode(NowPlaying.self, from: data)
    }

    func save() throws {
        try JSONEncoder.shared.encode(self).write(to: AppGroup.nowPlayingURL, options: .atomic)
    }
}

/// Location shared by the host app (which can show the CoreLocation prompt).
struct SharedLocation: Codable, Equatable, Sendable {
    var latitude: Double
    var longitude: Double
    var name: String
    var updated: Date

    static func load() -> SharedLocation? {
        guard let data = try? Data(contentsOf: AppGroup.locationURL) else { return nil }
        return try? JSONDecoder.shared.decode(SharedLocation.self, from: data)
    }

    func save() throws {
        try JSONEncoder.shared.encode(self).write(to: AppGroup.locationURL, options: .atomic)
    }
}

extension JSONEncoder {
    static let shared: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
extension JSONDecoder {
    static let shared: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
