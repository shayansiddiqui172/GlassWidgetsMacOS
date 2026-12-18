import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

enum TemperatureUnit: String, AppEnum {
    case celsius, fahrenheit
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Units")
    static let caseDisplayRepresentations: [TemperatureUnit: DisplayRepresentation] = [
        .celsius: "Celsius", .fahrenheit: "Fahrenheit",
    ]
}

enum ForecastStyle: String, AppEnum {
    case hourly, daily
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Forecast")
    static let caseDisplayRepresentations: [ForecastStyle: DisplayRepresentation] = [
        .hourly: "Next hours", .daily: "3 days",
    ]
}

struct WeatherConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Weather"
    static let description = IntentDescription("Current conditions from Open-Meteo.")

    @Parameter(title: "City", description: "Leave empty to use your current location.")
    var city: String?

    @Parameter(title: "Units", default: .celsius)
    var unit: TemperatureUnit

    @Parameter(title: "Forecast (medium size)", default: .hourly)
    var forecast: ForecastStyle

    init() {}
}

// MARK: - Timeline

struct WeatherEntry: TimelineEntry {
    let date: Date
    let snapshot: WeatherSnapshot?
    let forecast: ForecastStyle
    let message: String?
}

struct WeatherProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry {
        WeatherEntry(date: .now, snapshot: .sample, forecast: .hourly, message: nil)
    }

    func snapshot(for configuration: WeatherConfigIntent, in context: Context) async -> WeatherEntry {
        if context.isPreview { return placeholder(in: context) }
        return await makeEntry(configuration)
    }

    func timeline(for configuration: WeatherConfigIntent, in context: Context) async -> Timeline<WeatherEntry> {
        let entry = await makeEntry(configuration)
        // Refresh every ~20 minutes; retry sooner (15 min) when the fetch failed.
        let minutes = entry.message == nil ? 20 : 15
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(Double(minutes) * 60)))
    }

    private func makeEntry(_ config: WeatherConfigIntent) async -> WeatherEntry {
        do {
            let snap = try await WeatherService.fetch(city: config.city, fahrenheit: config.unit == .fahrenheit)
            return WeatherEntry(date: .now, snapshot: snap, forecast: config.forecast, message: nil)
        } catch WeatherError.noLocation {
            return WeatherEntry(date: .now, snapshot: nil, forecast: config.forecast,
                                message: "Open Glass Widgets to share your location, or set a city in Edit Widget.")
        } catch {
            return WeatherEntry(date: .now, snapshot: WeatherService.cached(), forecast: config.forecast,
                                message: "Weather unavailable")
        }
    }
}

// MARK: - Views

struct WeatherView: View {
    let entry: WeatherEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if let snap = entry.snapshot {
                if family == .systemSmall {
                    CurrentConditions(snap: snap, large: false)
                } else {
                    HStack(spacing: 12) {
                        CurrentConditions(snap: snap, large: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForecastStrip(snap: snap, style: entry.forecast)
                            .frame(width: 176)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "location.slash")
                        .widgetAccentedRenderingMode(.accented)
                        .font(.system(size: 20, weight: .light))
                        .opacity(0.7)
                    Spacer(minLength: 0)
                    Text("No location").font(.system(size: 14, weight: .medium))
                    Text(entry.message ?? "")
                        .font(.system(size: 11, weight: .medium)).opacity(0.7).lineLimit(3).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .widgetText(darkDesign: true)
    }
}

private struct CurrentConditions: View {
    let snap: WeatherSnapshot
    let large: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(snap.place)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "location.fill")
                    .widgetAccentedRenderingMode(.accented)
                    .font(.system(size: 8))
                    .opacity(0.6)
            }
            Text(Temperature.format(snap.temperature))
                .font(.system(size: large ? 48 : 42, weight: .thin))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Spacer(minLength: 2)
            Image(systemName: WeatherCondition.symbol(snap.code, isDay: snap.isDay))
                .widgetAccentedRenderingMode(.accentedDesaturated)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 17, weight: .regular))
                .padding(.bottom, 3)
            Text(WeatherCondition.text(snap.code))
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Text("H:\(Temperature.format(snap.high))  L:\(Temperature.format(snap.low))")
                .font(.system(size: 11, weight: .medium))
                .opacity(GlassStyle.Widget.secondaryText)
                .lineLimit(1)
        }
    }
}

private struct ForecastStrip: View {
    let snap: WeatherSnapshot
    let style: ForecastStyle

    var body: some View {
        ZStack {
            ForecastPanel(cornerRadius: 18)
            HStack(spacing: 0) {
                if style == .hourly && !snap.hours.isEmpty {
                    ForEach(snap.hours.prefix(4), id: \.self) { hour in
                        column(label: hourLabel(hour.time), symbol: WeatherCondition.symbol(hour.code, isDay: hour.isDay),
                               value: Temperature.format(hour.temperature), detail: nil)
                    }
                } else {
                    ForEach(Array(snap.days.prefix(3).enumerated()), id: \.offset) { index, day in
                        column(label: dayLabel(day.date, index: index), symbol: WeatherCondition.symbol(day.code),
                               value: Temperature.format(day.high), detail: Temperature.format(day.low))
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
        }
    }

    private func column(label: String, symbol: String, value: String, detail: String?) -> some View {
        VStack(spacing: 6) {
            Text(label).font(.system(size: 10.5, weight: .semibold)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: symbol)
                .widgetAccentedRenderingMode(.accentedDesaturated)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 15))
                .frame(height: 18)
            Text(value).font(.system(size: 13, weight: .medium)).lineLimit(1)
            if let detail { Text(detail).font(.system(size: 11, weight: .medium)).opacity(0.65).lineLimit(1) }
        }
        .frame(maxWidth: .infinity)
    }

    private func hourLabel(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted).hour(.defaultDigits(amPM: .narrow))
        style.timeZone = snap.timeZone
        return date.formatted(style)
    }

    private func dayLabel(_ date: Date, index: Int) -> String {
        if index == 0 { return "Today" }
        var style = Date.FormatStyle(date: .omitted, time: .omitted).weekday(.abbreviated)
        style.timeZone = snap.timeZone
        return date.formatted(style)
    }
}

enum Temperature {
    static func format(_ value: Double) -> String { "\(Int(value.rounded()))°" }
}

/// Full-colour design: skyline scenery under a cool scrim. Drawn only in fullColor; in
/// clear / tinted mode the system supplies the glass (the scenery is .desaturated if shown).
struct WeatherBackground: View {
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        if mode.isFullColor {
            ZStack {
                Color.clear.overlay(
                    Image("WeatherScenery")
                        .resizable()
                        .widgetAccentedRenderingMode(.desaturated)
                        .aspectRatio(contentMode: .fill)
                        .opacity(GlassStyle.Widget.weatherSceneryOpacity)
                )
                .clipped()
                LinearGradient(colors: [Palette.weatherScrimTop.opacity(GlassStyle.Widget.weatherScrimTop),
                                        Palette.weatherScrimBottom.opacity(GlassStyle.Widget.weatherScrimBottom)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        } else {
            Color.clear
        }
    }
}

struct WeatherWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.weather, intent: WeatherConfigIntent.self,
                               provider: WeatherProvider()) { entry in
            WeatherView(entry: entry)
                .containerBackground(for: .widget) { WeatherBackground() }
        }
        .configurationDisplayName("Weather")
        .description("Calm, glanceable weather from Open-Meteo.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
