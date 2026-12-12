import AppKit
import SwiftUI

@main
struct MacSnowApp: App {
    @NSApplicationDelegateAdaptor(SnowAppDelegate.self) private var delegate
    @StateObject private var settings = SnowSettings.shared

    var body: some Scene {
        MenuBarExtra("MacSnow", systemImage: settings.enabled ? "snowflake" : "snowflake.slash") {
            SnowControls(settings: settings)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class SnowAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        start(using: .shared)
    }

    func start(using settings: SnowSettings) {
        SnowDesktop.shared.start(settings: settings)
    }
}

enum SnowAction {
    case snowman, tree, gondola, delivery, plow, shake
}

enum Snowfall: String, CaseIterable, Identifiable {
    case flurry = "Flurry"
    case steady = "Steady"
    case storm = "Storm"

    var id: Self { self }
    var density: CGFloat {
        switch self {
        case .flurry: 0.44
        case .steady: 1
        case .storm: 1.8
        }
    }
}

@MainActor
final class SnowSettings: ObservableObject {
    static let shared = SnowSettings()
    private let defaults = UserDefaults.standard

    @Published var controlPanel: SnowControlPanel = .effects
    @Published var enabled: Bool { didSet { save(enabled, for: "enabled") } }
    @Published var snowfall: Snowfall { didSet { save(snowfall.rawValue, for: "snowfall") } }
    @Published var wind: Double { didSet { save(wind, for: "wind") } }
    @Published var windowSnow: Bool { didSet { save(windowSnow, for: "windowSnow") } }
    @Published var dockSnow: Bool { didSet { save(dockSnow, for: "dockSnow") } }
    @Published var shakeWindows: Bool { didSet { save(shakeWindows, for: "shakeWindows") } }
    @Published var quietMotion: Bool { didSet { save(quietMotion, for: "quietMotion") } }

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            "enabled": true, "snowfall": Snowfall.steady.rawValue, "wind": 0.22,
            "windowSnow": true, "dockSnow": true, "shakeWindows": true,
            "quietMotion": NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        ])
        enabled = defaults.bool(forKey: "enabled")
        snowfall = Snowfall(rawValue: defaults.string(forKey: "snowfall") ?? "") ?? .steady
        wind = min(1, max(0, defaults.double(forKey: "wind")))
        windowSnow = defaults.bool(forKey: "windowSnow")
        dockSnow = defaults.bool(forKey: "dockSnow")
        shakeWindows = defaults.bool(forKey: "shakeWindows")
        quietMotion = defaults.bool(forKey: "quietMotion")
    }

    private func save(_ value: Any, for key: String) {
        defaults.set(value, forKey: key)
    }
}
