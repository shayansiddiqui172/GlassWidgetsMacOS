import AppIntents
import Foundation

/// Transport commands, as Spotify's AppleScript dictionary spells them.
enum SpotifyCommand: String, CaseIterable, Sendable {
    case playPause = "playpause"
    case next = "next track"
    case previous = "previous track"

    /// Darwin notification used when the intent runs inside the sandboxed extension.
    /// Prefixed with the App Group id so a sandboxed process may post it.
    var notificationName: String {
        "\(AppGroup.identifier).spotify.\(rawValue.replacingOccurrences(of: " ", with: "-"))"
    }
}

// These intents are compiled into BOTH targets. Because they adopt AudioPlaybackIntent
// and exist in the app target, the system runs perform() in the host app's process
// (launching it in the background if needed) — where AppleScript is allowed.
// If a system ever runs one inside the extension instead, it relays the command
// to the host app with a Darwin notification rather than failing silently.

struct SpotifyPlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause Spotify"
    static let description = IntentDescription("Toggles playback in the Spotify app.")
    init() {}
    func perform() async throws -> some IntentResult {
        await SpotifyCommandRouter.send(.playPause)
        return .result()
    }
}

struct SpotifyNextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Track in Spotify"
    init() {}
    func perform() async throws -> some IntentResult {
        await SpotifyCommandRouter.send(.next)
        return .result()
    }
}

struct SpotifyPreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Track in Spotify"
    init() {}
    func perform() async throws -> some IntentResult {
        await SpotifyCommandRouter.send(.previous)
        return .result()
    }
}

enum SpotifyCommandRouter {
    static func send(_ command: SpotifyCommand) async {
        #if WIDGET_EXTENSION
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(command.notificationName as CFString),
                                             nil, nil, true)
        #else
        await SpotifyMonitor.shared.perform(command)
        #endif
    }
}
