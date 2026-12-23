import SwiftUI
import UIKit

enum Theme {
    /// Magenta, the course line colour on nautical and aviation charts. Only for simulated locations.
    static let fake = dynamic(light: 0xC2186B, dark: 0xFF5FA8)
    /// The familiar GPS dot blue. Only for real locations.
    static let real = dynamic(light: 0x0A6CFF, dark: 0x4C9BFF)
    static let wait = dynamic(light: 0xB86A00, dark: 0xFFB340)
    /// Supporting text on glass. The system's secondary style is too faint over a dark map.
    static let soft = Color.primary.opacity(0.78)
    /// Primary button fill, dark enough for white text in both appearances.
    static let action = dynamic(light: 0xC2186B, dark: 0xC9256F)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension View {
    /// Glass with a backing, for cards that hold text.
    func card(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color(UIColor.systemBackground).opacity(0.55), in: shape).glass(shape)
    }

    /// Liquid Glass on iOS 26 or later, blurred material on older versions.
    @ViewBuilder func glass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(interactive ? Glass.regular.interactive() : Glass.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
        #else
        background(.regularMaterial, in: shape)
        #endif
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.action, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.primary.opacity(configuration.isPressed ? 0.24 : 0.14), in: Capsule())
    }
}

/// Simulated location pin. The pulse runs only while iOS really reports this location.
struct FakeMarker: View {
    let live: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if live && !reduceMotion {
                // Driven by the clock. A repeating animation would also drag the pin across the map.
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2
                    Circle().stroke(Theme.fake, lineWidth: 2)
                        .frame(width: 30, height: 30)
                        .scaleEffect(1 + 1.6 * t)
                        .opacity(0.8 * (1 - t))
                }
            }
            Circle().fill(live ? Theme.fake : Color.white).frame(width: 30, height: 30)
                .overlay(Circle().strokeBorder(live ? Color.white : Theme.fake, lineWidth: 3.5))
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            Image(systemName: live ? "location.north.fill" : "plus")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(live ? Color.white : Theme.fake)
        }
        .frame(width: 80, height: 80)
        .allowsHitTesting(false)
    }
}

struct RealMarker: View {
    var body: some View {
        Circle().fill(Theme.real.opacity(0.25)).frame(width: 26, height: 26)
            .overlay(Circle().fill(Theme.real).frame(width: 13, height: 13)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2)))
            .allowsHitTesting(false)
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "appearance"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("Same as iPhone")
        case .light: return L("Light")
        case .dark: return L("Dark")
        }
    }

    static var saved: Appearance {
        UserDefaults.standard.string(forKey: key).flatMap { Appearance(rawValue: $0) } ?? .system
    }

    /// Set on the windows, so the map and open sheets change together. Call from the main thread.
    func apply() {
        let style: UIUserInterfaceStyle = self == .light ? .light : self == .dark ? .dark : .unspecified
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}
