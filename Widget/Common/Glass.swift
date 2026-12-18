import SwiftUI
import WidgetKit
import CoreText
import AppKit

// MARK: - Rendering-mode helpers
//
// fullColor : the widget's own colours, backgrounds and images (our full-colour design).
// accented  : macOS 26+ clear / tinted Liquid Glass. The system removes the container
//             background and draws its own glass; colour is flattened to white (plus the
//             accent group).
// vibrant   : monochrome desktop rendering; background removed.
// So we never draw our own glass: backgrounds exist only in fullColor, and hierarchy is
// built from size, weight and opacity, never hue or the background. Tuning values live
// in Shared/GlassStyle.swift.

extension WidgetRenderingMode {
    var isFullColor: Bool { self == .fullColor }
}

/// Muted tints for the weather widget's full-colour scrim.
enum Palette {
    static let weatherScrimTop = Color(red: 0.16, green: 0.24, blue: 0.36)
    static let weatherScrimBottom = Color(red: 0.36, green: 0.45, blue: 0.56)
}

/// Minimal container background: the system's neutral fill in fullColor, nothing otherwise
/// (in clear / tinted mode the system supplies the glass).
struct SystemWidgetBackground: View {
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        if mode.isFullColor { Rectangle().fill(.fill.tertiary) } else { Color.clear }
    }
}

/// A grouping panel (weather forecast): a faint fill only, no glass edge or blur.
struct ForecastPanel: View {
    var cornerRadius: CGFloat = 16
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(GlassStyle.Widget.panelFill))
    }
}

/// Text colour for widget content. In fullColor, widgets with a dark full-colour design
/// (music, weather) use white; the neutral ones (clock, Tao) use .primary so they adapt
/// to light and dark appearance. In accented / vibrant mode the system renders .primary
/// as white, so no fixed colour or shadow is applied there.
struct WidgetText: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode
    let darkDesign: Bool
    func body(content: Content) -> some View {
        if mode.isFullColor && darkDesign {
            content.foregroundStyle(Color.white)
        } else {
            content.foregroundStyle(.primary)
        }
    }
}

extension View {
    func widgetText(darkDesign: Bool) -> some View { modifier(WidgetText(darkDesign: darkDesign)) }
}

// MARK: - Bundled fonts

enum FontRegistry {
    static let files = ["Outfit-ExtraLight", "Oswald-Light"]

    /// ATSApplicationFontsPath in Info.plist registers them too; this is a belt-and-braces
    /// process-scope registration so the fonts resolve in every widget rendering process.
    static func register() {
        for name in files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) // "already registered" is fine
        }
    }
}

// MARK: - Typography

enum Typography {
    /// New York (system serif) with lining numerals forced on, so chapter numbers sit on the baseline.
    static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular) -> Font {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        var descriptor = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
        descriptor = descriptor.addingAttributes([
            .featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kNumberCaseType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kUpperCaseNumbersSelector,
            ]]
        ])
        let font = NSFont(descriptor: descriptor, size: size) ?? base
        return Font(font as CTFont)
    }
}
