import SwiftUI
import AppKit
import ServiceManagement
import WidgetKit

@main
struct GlassWidgetsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var spotify = SpotifyMonitor.shared
    @StateObject private var location = LocationSharer.shared
    @StateObject private var login = LoginItem()
    @StateObject private var lyricsWindow = LyricsWindowController.shared

    var body: some Scene {
        MenuBarExtra("Glass Widgets", systemImage: "square.grid.2x2") {
            Text(spotify.statusLine)
            if let problem = spotify.automationProblem {
                Text(problem)
                Button("Open Automation Settings…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                }
            }
            Toggle("Show Lyrics", isOn: Binding(get: { lyricsWindow.isVisible },
                                                set: { lyricsWindow.setVisible($0) }))
                .keyboardShortcut("l")
            Divider()
            Text(location.statusLine)
            Button("Update Location Now") { location.refresh() }
            Divider()
            Toggle("Launch at Login", isOn: Binding(get: { login.isEnabled }, set: { login.setEnabled($0) }))
            Button("Reload All Widgets") { WidgetCenter.shared.reloadAllTimelines() }
            Divider()
            Button("Quit Glass Widgets") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            SpotifyMonitor.shared.start()
            LocationSharer.shared.start()
            LyricsController.shared.start()
            LyricsWindowController.shared.restore()
        }
    }
}

/// Launch at login via SMAppService (macOS 13+). Appears in System Settings > General > Login Items.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var isEnabled = SMAppService.mainApp.status == .enabled

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("GlassWidgets: login item change failed: \(error.localizedDescription)")
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
