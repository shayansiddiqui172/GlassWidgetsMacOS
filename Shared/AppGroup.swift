import Foundation

/// The App Group shared by the host app and the widget extension.
/// The identifier is injected into both Info.plists from the APP_GROUP_ID build setting
/// (team-prefixed, which macOS accepts without a provisioning profile).
enum AppGroup {
    static let identifier: String =
        (Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String)
            .flatMap { $0.isEmpty || $0.hasPrefix(".") ? nil : $0 }
        ?? "com.shayansiddiqui.GlassWidgets"

    static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        // Fallback for unsigned builds: only the host app will see this.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GlassWidgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var nowPlayingURL: URL { containerURL.appendingPathComponent("now-playing.json") }
    static var locationURL: URL { containerURL.appendingPathComponent("location.json") }
    static var lyricsURL: URL { containerURL.appendingPathComponent("lyrics.json") }
    static func fileURL(_ name: String) -> URL { containerURL.appendingPathComponent(name) }
}

enum WidgetKind {
    static let clock = "GlassClockWidget"
    static let music = "GlassMusicWidget"
    static let weather = "GlassWeatherWidget"
    static let tao = "GlassTaoWidget"
}
