import AppIntents
import AppKit
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct MusicEntry: TimelineEntry {
    let date: Date
    let info: NowPlaying
    let artwork: NSImage?
    /// Lyrics for the current track (large size only) and the line current at `date`.
    var lyrics: SharedLyrics? = nil
    var lyricIndex: Int = -1

    static var sample: MusicEntry { MusicEntry(
        date: .now,
        info: NowPlaying(state: .playing, trackID: "sample", title: "Weightless", artist: "Marconi Union",
                         album: "Ambient Transmissions", artworkFile: nil, updated: .now),
        artwork: nil,
        lyrics: SharedLyrics(trackID: "sample", status: .synced,
                             lines: ["Drifting slowly", "Into the evening light", "Weightless, nothing holds me",
                                     "Breathe in, let go"].enumerated()
                                .map { LyricLine(id: $0.offset, time: Double($0.offset), text: $0.element) },
                             anchorPosition: 1, anchorDate: .now, isPlaying: false),
        lyricIndex: 1) }
}

/// The host app writes now-playing data (and, for the large size, lyrics with a playback
/// anchor) into the App Group and reloads only on track, play-state or seek changes.
/// For synced lyrics this provider emits one entry per line, so the widget advances on its own.
struct MusicProvider: TimelineProvider {
    func placeholder(in context: Context) -> MusicEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (MusicEntry) -> Void) {
        let entry = load(at: .now, family: context.family)
        completion(context.isPreview && !entry.info.hasTrack ? .sample : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MusicEntry>) -> Void) {
        let now = Date()
        let first = load(at: now, family: context.family)
        guard let lyrics = first.lyrics, lyrics.status == .synced, lyrics.isPlaying,
              first.info.state == .playing else {
            return completion(Timeline(entries: [first], policy: .never))
        }
        var entries = [first]
        var lastIndex = first.lyricIndex
        for (i, line) in lyrics.lines.enumerated() {
            let date = lyrics.date(for: line)
            guard date > now else { continue }
            // Lines sharing a start time collapse to the last of them.
            if i + 1 < lyrics.lines.count, lyrics.lines[i + 1].time == line.time { continue }
            let index = i
            guard index != lastIndex else { continue }
            lastIndex = index
            let e = MusicEntry(date: date, info: first.info, artwork: first.artwork, lyrics: lyrics, lyricIndex: index)
            entries.append(e)
            if entries.count >= 200 { break }
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func load(at date: Date, family: WidgetFamily) -> MusicEntry {
        let info = NowPlaying.load() ?? .notRunning
        let artwork = info.artworkFile.flatMap { NSImage(contentsOf: AppGroup.fileURL($0)) }
        var entry = MusicEntry(date: date, info: info, artwork: info.hasTrack ? artwork : nil)
        if family == .systemLarge, info.hasTrack, let lyrics = SharedLyrics.load(), lyrics.trackID == info.trackID {
            entry.lyrics = lyrics
            entry.lyricIndex = lyrics.index(at: date)
        }
        return entry
    }
}

// MARK: - Views

struct MusicView: View {
    let entry: MusicEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if entry.info.hasTrack {
                switch family {
                case .systemSmall: small
                case .systemLarge: large
                default: medium
                }
            } else {
                NothingPlayingView()
            }
        }
        .widgetText(darkDesign: true)
        .widgetURL(URL(string: "spotify:"))
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                AlbumArt(image: entry.artwork, size: 58, radius: 14)
                Spacer(minLength: 0)
                StateBadge(state: entry.info.state)
            }
            Spacer(minLength: 6)
            TrackText(info: entry.info, titleSize: 13, artistSize: 11.5)
            Spacer(minLength: 6)
            Controls(isPlaying: entry.info.state == .playing, size: 13, spacing: 0)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            AlbumArt(image: entry.artwork, size: 118, radius: 24)
            VStack(alignment: .leading, spacing: 0) {
                StateBadge(state: entry.info.state)
                Spacer(minLength: 4)
                TrackText(info: entry.info, titleSize: 15, artistSize: 12.5)
                if !entry.info.album.isEmpty {
                    Text(entry.info.album)
                        .font(.system(size: 11, weight: .medium))
                        .opacity(GlassStyle.Widget.tertiaryText)
                        .lineLimit(1)
                        .padding(.top, 2)
                }
                Spacer(minLength: 6)
                Controls(isPlaying: entry.info.state == .playing, size: 16, spacing: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Player on top, lyrics in a panel joined underneath.
    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                AlbumArt(image: entry.artwork, size: 92, radius: 20)
                VStack(alignment: .leading, spacing: 0) {
                    StateBadge(state: entry.info.state)
                    Spacer(minLength: 3)
                    TrackText(info: entry.info, titleSize: 15, artistSize: 12.5)
                    Spacer(minLength: 4)
                    Controls(isPlaying: entry.info.state == .playing, size: 14, spacing: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 92)

            LyricsPanel(lyrics: entry.lyrics, index: entry.lyricIndex)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The lyrics section of the large widget: previous line dimmed, the current line in bold,
/// then the next two, left-aligned on a faint panel so it reads as part of the player.
private struct LyricsPanel: View {
    let lyrics: SharedLyrics?
    let index: Int
    private typealias W = GlassStyle.Widget

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForecastPanel(cornerRadius: 18)
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var content: some View {
        switch lyrics?.status {
        case .synced?:
            if let lyrics { synced(lyrics.lines) }
        case .plain?:
            message("Lyrics for this song aren't synced")
        case .notFound?:
            message("No lyrics found for this song")
        case .loading?, nil:
            message("Finding lyrics…")
        }
    }

    /// The current line sits in the vertical centre of the panel, with the lines already sung
    /// above it and the upcoming ones below; each new line moves the lyrics up by one.
    private func synced(_ lines: [LyricLine]) -> some View {
        let current = max(index, 0)
        let before = lines[max(current - W.lyricsLinesBefore, 0)..<current]
        let after = lines[min(current + 1, lines.count)..<min(current + 1 + W.lyricsLinesAfter, lines.count)]
        return VStack(alignment: .leading, spacing: W.lyricsLineSpacing) {
            column(before)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottomLeading)
                .clipped()
            if lines.indices.contains(current) {
                row(lines[current])
            }
            column(after)
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Soft top and bottom edges, so partly visible lines fade out instead of being cut.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                                     .init(color: .black, location: 0.84), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    private func column(_ slice: ArraySlice<LyricLine>) -> some View {
        VStack(alignment: .leading, spacing: W.lyricsLineSpacing) {
            ForEach(slice) { row($0) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ line: LyricLine) -> some View {
        Text(line.text.isEmpty ? "♪" : line.text)
            .font(.system(size: W.lyricsLineSize, weight: .bold))
            .lineLimit(isLong(line) ? 2 : 1)
            .minimumScaleFactor(0.75)
            .opacity(opacity(for: line.id))
            .widgetAccentable(line.id == index)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: rowHeight(line), alignment: .top)
    }

    private func isLong(_ line: LyricLine) -> Bool { line.text.count > W.lyricsWrapCharacters }

    private func rowHeight(_ line: LyricLine) -> CGFloat {
        let one = (W.lyricsLineSize * 1.25).rounded(.up)
        return isLong(line) ? one * 2 : one
    }

    private func opacity(for id: Int) -> Double {
        if id == index { return 1 }
        return id < index ? W.lyricsPastOpacity : W.lyricsUpcomingOpacity
    }

    private func message(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "quote.bubble")
                .widgetAccentedRenderingMode(.accented)
                .font(.system(size: 15, weight: .regular))
                .opacity(W.secondaryText)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .opacity(W.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

/// Album art keeps its colours in every mode (.fullColor), with large rounded corners.
private struct AlbumArt: View {
    @Environment(\.widgetRenderingMode) private var mode
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                // The Clear widget style draws full-colour images partly see-through. Stacked
                // copies of the same picture keep its colours but make it (almost) solid.
                ZStack {
                    ForEach(0..<(mode == .accented ? GlassStyle.Widget.artOpacityLayers : 1), id: \.self) { _ in
                        Image(nsImage: image)
                            .resizable()
                            .widgetAccentedRenderingMode(.fullColor)
                            .aspectRatio(contentMode: .fill)
                    }
                }
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note")
                        .widgetAccentedRenderingMode(.accented)
                        .font(.system(size: size * 0.32, weight: .light))
                        .opacity(0.7)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

private struct TrackText: View {
    let info: NowPlaying
    let titleSize: CGFloat
    let artistSize: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(info.title)
                .font(.system(size: titleSize, weight: .medium))
                .lineLimit(1)
                .widgetAccentable()
            Text(info.artist)
                .font(.system(size: artistSize, weight: .medium))
                .opacity(GlassStyle.Widget.secondaryText)
                .lineLimit(1)
        }
    }
}

/// Play state as a symbol + word (never colour alone).
private struct StateBadge: View {
    let state: PlayerState
    var body: some View {
        Label(state == .playing ? "Playing" : "Paused",
              systemImage: state == .playing ? "waveform" : "pause")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 9.5, weight: .semibold))
            .textCase(.uppercase)
            .tracking(0.6)
            .opacity(GlassStyle.Widget.secondaryText)
            .lineLimit(1)
    }
}

private struct Controls: View {
    let isPlaying: Bool
    let size: CGFloat
    let spacing: CGFloat

    var body: some View {
        HStack(spacing: spacing) {
            control(SpotifyPreviousTrackIntent(), symbol: "backward.fill", label: "Previous track")
            Spacer(minLength: 0)
            control(SpotifyPlayPauseIntent(), symbol: isPlaying ? "pause.fill" : "play.fill",
                    label: isPlaying ? "Pause" : "Play", emphasis: true)
            Spacer(minLength: 0)
            control(SpotifyNextTrackIntent(), symbol: "forward.fill", label: "Next track")
        }
    }

    private func control(_ intent: some AppIntent, symbol: String, label: String, emphasis: Bool = false) -> some View {
        Button(intent: intent) {
            Image(systemName: symbol)
                .widgetAccentedRenderingMode(.accented)
                .font(.system(size: emphasis ? size * 1.25 : size, weight: .regular))
                .frame(width: size * 2.4, height: size * 2.0)
                .contentShape(Rectangle())
                .opacity(emphasis ? 1 : 0.8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .widgetAccentable(emphasis)
    }
}

struct NothingPlayingView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "music.note")
                .widgetAccentedRenderingMode(.accented)
                .font(.system(size: family == .systemSmall ? 22 : 26, weight: .light))
                .opacity(0.7)
                .widgetAccentable()
            Spacer(minLength: 0)
            Text("Nothing playing")
                .font(.system(size: family == .systemSmall ? 14 : 16, weight: .medium))
            Text("Open Spotify to start listening")
                .font(.system(size: 11.5, weight: .medium))
                .opacity(0.7)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Full-colour design: the album art, heavily blurred and darkened, behind white text.
/// Nothing is drawn in clear / tinted mode, where the system supplies the glass.
struct MusicBackground: View {
    let artwork: NSImage?
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        if mode.isFullColor {
            ZStack {
                Color(red: 0.17, green: 0.19, blue: 0.23)
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: GlassStyle.Widget.musicArtBlur, opaque: true)
                    Color.black.opacity(GlassStyle.Widget.musicArtScrim)
                }
            }
        } else {
            Color.clear
        }
    }
}

struct MusicWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.music, provider: MusicProvider()) { entry in
            MusicView(entry: entry)
                .containerBackground(for: .widget) { MusicBackground(artwork: entry.artwork) }
        }
        .configurationDisplayName("Spotify")
        .description("What's playing in Spotify, with playback controls. The large size adds synced lyrics.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
