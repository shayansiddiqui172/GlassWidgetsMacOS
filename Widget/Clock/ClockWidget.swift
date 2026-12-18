import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration (right-click > Edit Widget)

enum ClockFont: String, AppEnum {
    case outfit, rounded, newYork, mono, oswald

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Font")
    static let caseDisplayRepresentations: [ClockFont: DisplayRepresentation] = [
        .outfit: "Outfit ExtraLight",
        .rounded: "SF Rounded",
        .newYork: "New York",
        .mono: "SF Mono",
        .oswald: "Oswald Light (condensed)",
    ]

    func font(size: CGFloat) -> Font {
        switch self {
        case .outfit: return .custom("OutfitThin-ExtraLight", size: size)
        case .rounded: return .system(size: size, weight: .thin, design: .rounded)
        case .newYork: return .system(size: size, weight: .light, design: .serif)
        case .mono: return .system(size: size, weight: .ultraLight, design: .monospaced)
        case .oswald: return .custom("Oswald-Light", size: size)
        }
    }

    /// Optical size tweaks so each face feels equally large.
    var scale: CGFloat {
        switch self {
        case .oswald: return 1.12
        case .mono: return 0.86
        default: return 1
        }
    }
}

struct ClockConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Clock"
    static let description = IntentDescription("A quiet, minimal clock.")

    @Parameter(title: "Font", default: .outfit)
    var font: ClockFont

    init() {}
}

// MARK: - Timeline

struct ClockEntry: TimelineEntry {
    let date: Date
    let font: ClockFont
}

struct ClockProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ClockEntry { ClockEntry(date: .now, font: .outfit) }

    func snapshot(for configuration: ClockConfigIntent, in context: Context) async -> ClockEntry {
        ClockEntry(date: .now, font: configuration.font)
    }

    // The time and date are rendered live by the system (TimeDataSource.currentDate),
    // so a single entry is enough: no timers, no per-minute entries.
    func timeline(for configuration: ClockConfigIntent, in context: Context) async -> Timeline<ClockEntry> {
        Timeline(entries: [ClockEntry(date: .now, font: configuration.font)], policy: .never)
    }
}

// MARK: - View

struct ClockView: View {
    let entry: ClockEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    private var timeSize: CGFloat { (family == .systemSmall ? 50 : 76) * entry.font.scale }

    var body: some View {
        VStack(alignment: .center, spacing: family == .systemSmall ? 2 : 4) {
            // Live, system-updated time (equivalent of Text(.now, style: .time), but ticking).
            Text(.currentDate, format: Date.FormatStyle(date: .omitted, time: .omitted)
                .hour(.defaultDigits(amPM: .omitted)).minute())
                .font(entry.font.font(size: timeSize))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .widgetAccentable()
            Text(.currentDate, format: Date.FormatStyle(date: .omitted, time: .omitted)
                .weekday(.wide).month(.abbreviated).day())
                .font(.system(size: family == .systemSmall ? 11 : 12, weight: .medium))
                .tracking(0.4)
                .opacity(GlassStyle.Widget.secondaryText)
                .lineLimit(1)
        }
        .multilineTextAlignment(.center)
        .widgetText(darkDesign: false)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(family == .systemSmall ? 4 : 8)
    }
}

struct ClockWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.clock, intent: ClockConfigIntent.self, provider: ClockProvider()) { entry in
            ClockView(entry: entry)
                .containerBackground(for: .widget) { SystemWidgetBackground() }
        }
        .configurationDisplayName("Clock")
        .description("Minimal time and date. Right-click › Edit to choose a font.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
