import Combine
import Foundation
import WidgetKit

enum LyricsState: Equatable {
    case idle
    case loading
    case synced([LyricLine])
    case plain(String)
    case notFound
    case failed
}

/// Looks up lyrics for the current Spotify track on LRCLIB (lrclib.net: free, no API key).
/// Lookups happen only while the lyrics window is open or a large Spotify widget is on the
/// desktop, and each track is fetched once. What is sent: track title, artist, album and
/// duration. Nothing else. For the widget, the result is mirrored into the App Group.
@MainActor
final class LyricsController: ObservableObject {
    static let shared = LyricsController()

    @Published private(set) var state: LyricsState = .idle
    static let leadTime: TimeInterval = SharedLyrics.leadTime

    private var windowActive = false
    private var widgetActive = false
    private var active: Bool { windowActive || widgetActive }
    private var currentTrackID: String?
    private var cache: [String: LyricsState] = [:]
    private var task: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []
    private var published: SharedLyrics?
    private var presenceTimer: Timer?

    private init() {
        SpotifyMonitor.shared.$nowPlaying
            .map { $0.hasTrack ? $0 : nil }
            .removeDuplicates { $0?.trackID == $1?.trackID }
            .sink { [weak self] info in
                Task { @MainActor in
                    self?.checkWidgetPresence()
                    self?.trackChanged(info)
                }
            }
            .store(in: &subscriptions)
        // Every poll (2 s): keep the widget's copy in step with play state and seeks.
        SpotifyMonitor.shared.$clock
            .sink { [weak self] _ in Task { @MainActor in self?.syncWidget() } }
            .store(in: &subscriptions)
        $state
            .sink { [weak self] _ in Task { @MainActor in self?.syncWidget() } }
            .store(in: &subscriptions)
    }

    /// Starts watching for a large Spotify widget on the desktop.
    func start() {
        checkWidgetPresence()
        let t = Timer(timeInterval: 20, repeats: true) { _ in
            Task { @MainActor in LyricsController.shared.checkWidgetPresence() }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        presenceTimer = t
    }

    /// Called when the lyrics window opens or closes.
    func setActive(_ isActive: Bool) {
        windowActive = isActive
        activationChanged()
    }

    private func checkWidgetPresence() {
        WidgetCenter.shared.getCurrentConfigurations { result in
            let placed = (try? result.get())?.contains {
                $0.kind == WidgetKind.music && $0.family == .systemLarge
            } ?? false
            Task { @MainActor in
                let shared = LyricsController.shared
                guard shared.widgetActive != placed else { return }
                shared.widgetActive = placed
                shared.activationChanged()
            }
        }
    }

    private func activationChanged() {
        if active {
            let info = SpotifyMonitor.shared.nowPlaying
            trackChanged(info.hasTrack ? info : nil)
        } else {
            task?.cancel()
            currentTrackID = nil
            state = .idle
        }
    }

    private func trackChanged(_ info: NowPlaying?) {
        guard active else { return }
        guard let info else { currentTrackID = nil; task?.cancel(); state = .idle; return }
        guard info.trackID != currentTrackID else { return }
        currentTrackID = info.trackID
        task?.cancel()
        if let cached = cache[info.trackID] { state = cached; return }
        state = .loading
        // Duration comes from the playback clock; it may lag a poll behind a track change.
        let clock = SpotifyMonitor.shared.clock
        let duration = clock?.trackID == info.trackID ? clock?.duration : nil
        task = Task { [weak self] in
            let result = await LRCLib.lookup(title: info.title, artist: info.artist,
                                             album: info.album, duration: duration)
            guard !Task.isCancelled, let self, self.currentTrackID == info.trackID else { return }
            if result != .failed { self.cache[info.trackID] = result }
            self.state = result
        }
    }

    // MARK: Widget mirror

    /// Writes lyrics + a playback anchor for the large widget, and reloads it only when the
    /// track, lyrics or play state change, or playback drifts (a seek) by more than 1.5 s.
    private func syncWidget() {
        guard widgetActive else { return }
        let info = SpotifyMonitor.shared.nowPlaying
        guard info.hasTrack, let clock = SpotifyMonitor.shared.clock, clock.trackID == info.trackID else { return }

        let now = Date()
        let status: SharedLyrics.Status
        var lines: [LyricLine] = []
        switch state {
        case .idle, .loading: status = .loading
        case .notFound, .failed: status = .notFound
        case .synced(let l): status = .synced; lines = l
        case .plain(let text):
            status = .plain
            lines = text.split(whereSeparator: \.isNewline).enumerated()
                .map { LyricLine(id: $0.offset, time: 0, text: String($0.element)) }
        }
        let next = SharedLyrics(trackID: info.trackID, status: status, lines: lines,
                                anchorPosition: clock.position(at: now), anchorDate: now,
                                isPlaying: clock.isPlaying)

        if let old = published, old.trackID == next.trackID, old.status == next.status,
           old.lines == next.lines, old.isPlaying == next.isPlaying {
            let expected = old.anchorPosition + (old.isPlaying ? now.timeIntervalSince(old.anchorDate) : 0)
            if abs(expected - next.anchorPosition) < 1.5 { return }
        }
        published = next
        do { try next.save() } catch { NSLog("GlassWidgets: could not save lyrics: \(error)") }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.music)
    }
}

// MARK: - LRCLIB client

enum LRCLib {
    private struct Record: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        let instrumental: Bool?
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        // LRCLIB asks clients to identify themselves; app name only, nothing personal.
        config.httpAdditionalHeaders = ["User-Agent": "GlassWidgets/1.0"]
        return URLSession(configuration: config)
    }()

    static func lookup(title: String, artist: String, album: String, duration: TimeInterval?) async -> LyricsState {
        // 1. Exact match (needs duration). 2. Search, preferring a result with synced lyrics.
        if let duration {
            var items = [URLQueryItem(name: "track_name", value: title),
                         URLQueryItem(name: "artist_name", value: artist),
                         URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
            if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
            switch await fetch(path: "/api/get", items, as: Record.self) {
            case .success(let record): if let state = state(for: record) { return state }
            case .notFound: break
            case .failure: return .failed
            }
        }
        let search = [URLQueryItem(name: "track_name", value: title),
                      URLQueryItem(name: "artist_name", value: artist)]
        switch await fetch(path: "/api/search", search, as: [Record].self) {
        case .success(let records):
            let best = records.first { !($0.syncedLyrics ?? "").isEmpty } ?? records.first
            return best.flatMap(state(for:)) ?? .notFound
        case .notFound: return .notFound
        case .failure: return .failed
        }
    }

    private static func state(for record: Record) -> LyricsState? {
        if let synced = record.syncedLyrics, case let lines = parseLRC(synced), !lines.isEmpty {
            return .synced(lines)
        }
        if let plain = record.plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return .plain(plain)
        }
        if record.instrumental == true { return .plain("♪ Instrumental") }
        return nil
    }

    private enum FetchResult<T> { case success(T), notFound, failure }

    private static func fetch<T: Decodable>(path: String, _ items: [URLQueryItem], as: T.Type) async -> FetchResult<T> {
        var components = URLComponents(string: "https://lrclib.net")!
        components.path = path
        components.queryItems = items
        guard let url = components.url else { return .failure }
        do {
            let (data, response) = try await session.data(from: url)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 { return .notFound }
            guard (200..<300).contains(code) else { return .failure }
            return .success(try JSONDecoder().decode(T.self, from: data))
        } catch {
            return .failure
        }
    }

    /// Parses LRC: lines like "[01:23.45] text", possibly with several time tags per line.
    static func parseLRC(_ lrc: String) -> [LyricLine] {
        let tag = /\[(\d+):(\d+(?:[.:]\d+)?)\]/
        var timed: [(TimeInterval, String)] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            let matches = line.matches(of: tag)
            guard let last = matches.last else { continue }
            let text = line[last.range.upperBound...].trimmingCharacters(in: .whitespaces)
            for m in matches {
                let minutes = Double(m.output.1) ?? 0
                let seconds = Double(m.output.2.replacingOccurrences(of: ":", with: ".")) ?? 0
                timed.append((minutes * 60 + seconds, text))
            }
        }
        return timed.sorted { $0.0 < $1.0 }.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}
