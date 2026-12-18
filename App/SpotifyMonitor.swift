import AppKit
import Foundation
import WidgetKit

/// Polls the Spotify desktop app over AppleScript every 2 seconds, mirrors the current
/// track into the App Group, and reloads the Music widget only when something visible changes.
@MainActor
final class SpotifyMonitor: ObservableObject {
    static let shared = SpotifyMonitor()

    @Published private(set) var nowPlaying: NowPlaying = .notRunning
    @Published private(set) var automationProblem: String?
    /// Playback position for the lyrics window (not shared with the widget, not saved).
    @Published private(set) var clock: PlaybackClock?

    private static let bundleID = "com.spotify.client"
    private static let separator = "\u{1F}"
    private var timer: Timer?
    private var lastSignature: String?
    private var pendingArtworkURL: String?
    private var completedArtwork: (url: String, file: String?)?
    private var artworkTask: Task<Void, Never>?
    private var commandObservers: [String] = []

    var statusLine: String {
        switch nowPlaying.state {
        case .notRunning: return "Spotify: not running"
        case .stopped: return "Spotify: stopped"
        case .playing: return "▶︎ \(nowPlaying.title) — \(nowPlaying.artist)"
        case .paused: return "❙❙ \(nowPlaying.title) — \(nowPlaying.artist)"
        }
    }

    private init() {}

    func start() {
        guard timer == nil else { return }
        if let saved = NowPlaying.load() { nowPlaying = saved; lastSignature = saved.signature }
        // Always republish on launch so a stale "playing" state from a previous session is corrected.
        lastSignature = nil
        listenForWidgetCommands()
        poll()
        let t = Timer(timeInterval: 2, repeats: true) { _ in
            Task { @MainActor in SpotifyMonitor.shared.poll() }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Commands

    func perform(_ command: SpotifyCommand) {
        guard isSpotifyRunning else { return }
        _ = run("tell application \"Spotify\" to \(command.rawValue)")
        // Pick up the new state quickly instead of waiting for the next tick.
        poll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { SpotifyMonitor.shared.poll() }
    }

    /// Fallback path: commands relayed from the widget extension via Darwin notifications.
    private func listenForWidgetCommands() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for command in SpotifyCommand.allCases {
            let name = command.notificationName
            CFNotificationCenterAddObserver(center, nil, { _, _, cfName, _, _ in
                guard let raw = cfName?.rawValue as String?,
                      let cmd = SpotifyCommand.allCases.first(where: { $0.notificationName == raw }) else { return }
                Task { @MainActor in SpotifyMonitor.shared.perform(cmd) }
            }, name as CFString, nil, .deliverImmediately)
            commandObservers.append(name)
        }
    }

    // MARK: Polling

    private var isSpotifyRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    func poll() {
        // Never use AppleScript to *launch* Spotify: check that it is running first.
        guard isSpotifyRunning else { clock = nil; return publish(.notRunning, artworkURL: nil) }

        let script = """
        tell application "Spotify"
            set s to player state as string
            if s is "stopped" then return s
            set t to current track
            set sep to character id 31
            -- Position and duration as whole milliseconds, so the decimal separator never matters.
            set p to (round ((player position) * 1000))
            return s & sep & (id of t) & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & (artwork url of t) & sep & p & sep & (duration of t)
        end tell
        """
        guard let output = run(script) else { return }
        let parts = output.components(separatedBy: Self.separator)
        if parts.count < 6 {
            clock = nil
            return publish(NowPlaying(state: .stopped, trackID: "", title: "", artist: "", album: "",
                                      artworkFile: nil, updated: Date()), artworkURL: nil)
        }
        let state: PlayerState = parts[0] == "playing" ? .playing : (parts[0] == "paused" ? .paused : .stopped)
        let info = NowPlaying(state: state, trackID: parts[1], title: parts[2], artist: parts[3], album: parts[4],
                              artworkFile: nil,
                              updated: Date())
        if parts.count >= 8, let posMS = Double(parts[6]), let durMS = Double(parts[7]) {
            clock = PlaybackClock(trackID: info.trackID, position: posMS / 1000, duration: durMS / 1000,
                                  isPlaying: state == .playing, sampledAt: Date())
        } else {
            clock = nil
        }
        publish(info, artworkURL: parts[5].isEmpty ? nil : parts[5])
    }

    private func publish(_ info: NowPlaying, artworkURL: String?) {
        var info = info
        guard info.hasTrack, let artworkURL else { return commit(info) }
        if let done = completedArtwork, done.url == artworkURL {
            info.artworkFile = done.file
            return commit(info)
        }
        // New artwork: download once, then write + reload a single time.
        if pendingArtworkURL == artworkURL { return }
        pendingArtworkURL = artworkURL
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let file = await ArtworkStore.download(artworkURL, trackID: info.trackID)
            guard !Task.isCancelled, let self else { return }
            self.pendingArtworkURL = nil
            self.completedArtwork = (artworkURL, file)
            info.artworkFile = file
            self.commit(info)
        }
    }

    private func commit(_ info: NowPlaying) {
        nowPlaying = info
        guard info.signature != lastSignature else { return }
        lastSignature = info.signature
        do { try info.save() } catch { NSLog("GlassWidgets: could not save now playing: \(error)") }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.music)
    }

    // MARK: AppleScript

    private func run(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 {
                automationProblem = "Allow Glass Widgets to control Spotify in Privacy & Security > Automation."
            } else if code != -600 && code != -609 { // not running / connection invalid: transient
                NSLog("GlassWidgets: AppleScript error \(code): \(error[NSAppleScript.errorMessage] ?? "")")
            }
            return nil
        }
        automationProblem = nil
        return result?.stringValue
    }
}

/// A playback position sample; `now(at:)` extrapolates between the 2-second polls.
struct PlaybackClock: Equatable {
    let trackID: String
    let position: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let sampledAt: Date

    func position(at date: Date) -> TimeInterval {
        guard isPlaying else { return position }
        return min(position + date.timeIntervalSince(sampledAt), duration)
    }
}

/// Downloads album art, downsizes it (widgets have a tight memory budget) and stores it in the App Group.
enum ArtworkStore {
    static func download(_ urlString: String, trackID: String) async -> String? {
        guard let url = URL(string: urlString),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let image = NSImage(data: data),
              let jpeg = resizedJPEG(image, maxPixels: 320) else { return nil }
        let safeID = trackID.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        let name = "artwork-\(String(String.UnicodeScalarView(safeID)).suffix(40)).jpg"
        do {
            try jpeg.write(to: AppGroup.fileURL(name), options: .atomic)
            removeOldArtwork(keeping: name)
            return name
        } catch {
            return nil
        }
    }

    private static func resizedJPEG(_ image: NSImage, maxPixels: CGFloat) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, maxPixels / CGFloat(max(cg.width, cg.height)))
        let w = Int(CGFloat(cg.width) * scale), h = Int(CGFloat(cg.height) * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    private static func removeOldArtwork(keeping name: String) {
        let dir = AppGroup.containerURL
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for f in files where f.hasPrefix("artwork-") && f != name {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
    }
}
