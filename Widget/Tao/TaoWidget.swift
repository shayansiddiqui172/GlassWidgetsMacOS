import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

enum TaoMode: String, AppEnum {
    case daily, pick
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Chapter")
    static let caseDisplayRepresentations: [TaoMode: DisplayRepresentation] = [
        .daily: "Random daily", .pick: "Pick a chapter",
    ]
}

struct TaoConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tao Te Ching"
    static let description = IntentDescription("A chapter of the Tao Te Ching, James Legge's 1891 translation.")

    @Parameter(title: "Show", default: .daily)
    var mode: TaoMode

    @Parameter(title: "Chapter number", default: 1, inclusiveRange: (1, 81))
    var chapter: Int

    static var parameterSummary: some ParameterSummary {
        When(\.$mode, .equalTo, TaoMode.pick) {
            Summary("Show \(\.$mode)") { \.$chapter }
        } otherwise: {
            Summary("Show \(\.$mode)")
        }
    }

    init() {}
}

// MARK: - Timeline

struct TaoEntry: TimelineEntry {
    let date: Date
    let chapter: TaoChapter
}

struct TaoProvider: AppIntentTimelineProvider {
    private static let fallback = TaoChapter(
        number: 1, text: "The Tao that can be trodden is not the enduring and unchanging Tao.",
        excerpt: "The Tao that can be trodden is not the enduring and unchanging Tao.",
        medium: "The Tao that can be trodden is not the enduring and unchanging Tao.",
        large: "The Tao that can be trodden is not the enduring and unchanging Tao.")

    func placeholder(in context: Context) -> TaoEntry {
        TaoEntry(date: .now, chapter: TaoStore.chapter(47) ?? Self.fallback)
    }

    func snapshot(for configuration: TaoConfigIntent, in context: Context) async -> TaoEntry {
        entry(for: configuration, at: .now)
    }

    /// One entry for today; the system asks again just after local midnight, so the
    /// chapter changes without the host app running. Reloads on the same day pick the same chapter.
    func timeline(for configuration: TaoConfigIntent, in context: Context) async -> Timeline<TaoEntry> {
        let now = Date()
        return Timeline(entries: [entry(for: configuration, at: now)],
                        policy: .after(TaoStore.nextMidnight(after: now)))
    }

    private func entry(for configuration: TaoConfigIntent, at date: Date) -> TaoEntry {
        let number = configuration.mode == .pick
            ? min(max(configuration.chapter, 1), 81)
            : TaoStore.dailyChapterNumber(for: date)
        return TaoEntry(date: Calendar.current.startOfDay(for: date),
                        chapter: TaoStore.chapter(number) ?? Self.fallback)
    }
}

// MARK: - View

struct TaoView: View {
    let entry: TaoEntry
    @Environment(\.widgetFamily) private var family

    private var label: String {
        family == .systemSmall ? "Ch. \(entry.chapter.number)" : "Chapter \(entry.chapter.number)"
    }

    private var passage: String {
        switch family {
        case .systemSmall: return entry.chapter.excerpt
        case .systemMedium: return entry.chapter.medium
        default: return entry.chapter.large
        }
    }

    private var metrics: (body: CGFloat, label: CGFloat, spacing: CGFloat, lines: Int, margin: CGFloat) {
        switch family {
        case .systemSmall: return (13, 10.5, 4, 6, 6)
        case .systemMedium: return (13.5, 11, 4.5, 6, 10)
        default: return (15, 12, 6.5, 19, 12)
        }
    }

    var body: some View {
        let m = metrics
        VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(Typography.serif(m.label, weight: .semibold))
                    .tracking(0.6)
                    .opacity(GlassStyle.Widget.secondaryText)
                    .widgetAccentable()
                Spacer(minLength: 0)
                if family != .systemSmall {
                    Text("\(entry.chapter.number) / 81")
                        .font(Typography.serif(m.label - 1, weight: .medium))
                        .opacity(GlassStyle.Widget.tertiaryText)
                }
            }
            Text(passage)
                .font(Typography.serif(m.body, weight: .regular))
                .lineSpacing(m.spacing)
                .lineLimit(m.lines)
                .minimumScaleFactor(0.72)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if family == .systemLarge {
                Text("Lao-Tse  ·  tr. James Legge, 1891")
                    .font(Typography.serif(10.5, weight: .medium))
                    .opacity(GlassStyle.Widget.tertiaryText)
            }
        }
        .widgetText(darkDesign: false)
        .padding(m.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct TaoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.tao, intent: TaoConfigIntent.self, provider: TaoProvider()) { entry in
            TaoView(entry: entry)
                // Neutral system fill in full colour; the system's own glass in clear / tinted mode.
                .containerBackground(for: .widget) { SystemWidgetBackground() }
        }
        .configurationDisplayName("Tao Te Ching")
        .description("A new chapter each day — all 81 before any repeats.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
