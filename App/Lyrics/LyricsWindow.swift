import AppKit
import SwiftUI

/// A floating, non-activating panel that shows the current Spotify lyrics on clear
/// Liquid Glass (the Dock's look). The window itself is fully transparent: the only
/// surface is the SwiftUI glass, so the wallpaper shows straight through. Drag it anywhere;
/// its position is remembered. Tuning values: Shared/GlassStyle.swift (GlassStyle.Lyrics).
@MainActor
final class LyricsWindowController: ObservableObject {
    static let shared = LyricsWindowController()
    private static let visibleKey = "LyricsWindowVisible"

    @Published private(set) var isVisible = false
    private var panel: NSPanel?

    private init() {}

    func restore() {
        if UserDefaults.standard.bool(forKey: Self.visibleKey) { setVisible(true) }
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        UserDefaults.standard.set(visible, forKey: Self.visibleKey)
        LyricsController.shared.setActive(visible)
        if visible {
            let panel = panel ?? makePanel()
            self.panel = panel
            panel.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let size = GlassStyle.Lyrics.size
        let panel = LyricsPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false            // the glass draws its own edge; no extra shadow
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: LyricsView())
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        if !panel.setFrameUsingName("LyricsPanel"), let screen = NSScreen.main {
            let v = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: v.midX - size.width / 2, y: v.minY + 120))
        }
        panel.setFrameAutosaveName("LyricsPanel")
        return panel
    }
}

private final class LyricsPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - View

struct LyricsView: View {
    @ObservedObject private var lyrics = LyricsController.shared
    @ObservedObject private var spotify = SpotifyMonitor.shared
    @State private var hovering = false
    private typealias S = GlassStyle.Lyrics

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content
                .padding(S.padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(S.textShadowOpacity), radius: S.textShadowRadius, y: 0.5)
                .contentShape(.rect)
                .gesture(WindowDragGesture())

            if hovering {
                Button { LyricsWindowController.shared.setVisible(false) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .glassEffect(.clear, in: .circle)
                .padding(12)
                .accessibilityLabel("Close lyrics")
            }
        }
        .frame(width: S.size.width, height: S.size.height)
        .background(Color.white.opacity(S.extraTint), in: .rect(cornerRadius: S.cornerRadius))
        .glassEffect(.clear, in: .rect(cornerRadius: S.cornerRadius))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    @ViewBuilder private var content: some View {
        if !spotify.nowPlaying.hasTrack {
            status("Nothing playing in Spotify")
        } else {
            switch lyrics.state {
            case .idle, .loading: status("Finding lyrics…")
            case .notFound: status("No lyrics found for this song")
            case .failed: status("Couldn't reach the lyrics service")
            case .plain(let text): PlainLyrics(text: text)
            case .synced(let lines): SyncedLyrics(lines: lines, clock: spotify.clock,
                                                  trackID: spotify.nowPlaying.trackID)
            }
        }
    }

    private func status(_ text: String) -> some View {
        VStack(spacing: 4) {
            Text(spotify.nowPlaying.hasTrack ? spotify.nowPlaying.title : "Lyrics")
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .opacity(S.statusTextOpacity)
        }
    }
}

/// Previous, current and next lines, centred, advancing with playback.
private struct SyncedLyrics: View {
    let lines: [LyricLine]
    let clock: PlaybackClock?
    let trackID: String
    private typealias S = GlassStyle.Lyrics

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            let index = currentIndex(at: context.date)
            VStack(spacing: 8) {
                line(at: index - 1, opacity: S.distantLineOpacity, size: S.neighbourLineSize)
                line(at: index, opacity: 1, size: S.currentLineSize, current: true)
                line(at: index + 1, opacity: S.neighbourLineOpacity, size: S.neighbourLineSize)
            }
            .animation(.easeInOut(duration: 0.3), value: index)
        }
    }

    private func currentIndex(at date: Date) -> Int {
        guard let clock, clock.trackID == trackID else { return -1 }
        let t = clock.position(at: date) + LyricsController.leadTime
        return (lines.lastIndex { $0.time <= t }) ?? -1
    }

    @ViewBuilder
    private func line(at i: Int, opacity: Double, size: CGFloat, current: Bool = false) -> some View {
        let text = lines.indices.contains(i) ? lines[i].text : ""
        Text(text.isEmpty ? (current && i >= 0 ? "♪" : " ") : text)
            .font(.system(size: size, weight: current ? .bold : .semibold))
            .multilineTextAlignment(.center)
            .lineLimit(current ? 2 : 1)
            .minimumScaleFactor(0.75)
            .opacity(opacity)
            .frame(maxWidth: .infinity)
            .id(i)
            .transition(.opacity)
    }
}

/// Unsynced lyrics: scrollable text.
private struct PlainLyrics: View {
    let text: String
    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
    }
}
