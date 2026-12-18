import CoreGraphics

/// Every clarity / glass tuning value for Glass Widgets, in one place.
/// The widgets never draw their own glass: in clear / tinted mode the system supplies it.
/// These values only shape the full-colour designs and the lyrics window.
enum GlassStyle {

    /// Desktop widgets (full-colour mode only, except `panelFill` and the opacities).
    enum Widget {
        /// Music: blurred album art behind the content, darkened for white text.
        static let musicArtBlur: CGFloat = 28
        static let musicArtScrim: Double = 0.38
        /// Weather: skyline scenery and the cool scrim over it.
        static let weatherSceneryOpacity: Double = 0.9
        static let weatherScrimTop: Double = 0.55
        static let weatherScrimBottom: Double = 0.2
        /// Forecast grouping panel fill (white).
        static let panelFill: Double = 0.12
        /// Text hierarchy by opacity (accented mode flattens colour, so this is the hierarchy).
        static let secondaryText: Double = 0.7
        static let tertiaryText: Double = 0.55
        /// Large Spotify widget lyrics: one size for every line (so the scroll is smooth);
        /// the current line is fully opaque, the others dimmed.
        static let lyricsLineSize: CGFloat = 15
        static let lyricsLineSpacing: CGFloat = 9
        static let lyricsPastOpacity: Double = 0.28
        /// Rows drawn above / below the centred current line (extra ones are clipped).
        static let lyricsLinesBefore = 3
        static let lyricsLinesAfter = 4
        static let lyricsUpcomingOpacity: Double = 0.45
        /// Lines longer than this get a two-line row (wider ones shrink slightly to fit).
        static let lyricsWrapCharacters = 32
        /// Copies of the album art stacked in the Clear style, which draws images see-through.
        static let artOpacityLayers = 3
    }

    /// The lyrics panel in the host app (Liquid Glass, clear variant).
    enum Lyrics {
        static let cornerRadius: CGFloat = 28
        static let size = CGSize(width: 560, height: 190)
        static let padding: CGFloat = 26
        /// Optional white wash under the text, on top of the clear glass. 0 = pure Dock-like glass.
        static let extraTint: Double = 0
        /// Very soft text shadow so white text holds up over light wallpaper.
        static let textShadowOpacity: Double = 0.2
        static let textShadowRadius: CGFloat = 2.5
        static let currentLineSize: CGFloat = 24
        static let neighbourLineSize: CGFloat = 15
        static let neighbourLineOpacity: Double = 0.6
        static let distantLineOpacity: Double = 0.32
        static let statusTextOpacity: Double = 0.7
    }
}
