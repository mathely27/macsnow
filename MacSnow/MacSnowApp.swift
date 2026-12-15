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

    func applicationWillTerminate(_ notification: Notification) {
        SnowDesktop.shared.stop()
        WinterMusic.shared.stop()
    }

    func start(using settings: SnowSettings) {
        SnowDesktop.shared.start(settings: settings)
    }
}

enum SnowAction {
    case snowman, tree, gondola, delivery, plow, shake, snowball
}

enum SnowDirection: String, CaseIterable {
    case right = "Left to right"
    case left = "Right to left"

    var sign: CGFloat { self == .right ? 1 : -1 }
}

enum SnowLayer: String, CaseIterable {
    case front = "In front"
    case behind = "Behind"
}

@MainActor
final class SnowSettings: ObservableObject {
    static let shared = SnowSettings()
    private let defaults = UserDefaults.standard

    @Published var controlPanel: SnowControlPanel = .effects
    @Published var enabled: Bool { didSet { save(enabled, for: "enabled") } }
    @Published var intensity: Double { didSet { save(intensity, for: "intensity") } }
    @Published var direction: SnowDirection { didSet { save(direction.rawValue, for: "direction") } }
    @Published var layer: SnowLayer { didSet { save(layer.rawValue, for: "layer") } }
    @Published var wind: Double { didSet { save(wind, for: "wind") } }
    @Published var cursorWind: Bool { didSet { save(cursorWind, for: "cursorWind") } }
    @Published var cursorStrength: Double { didSet { save(cursorStrength, for: "cursorStrength") } }
    @Published var holidayLights: Bool { didSet { save(holidayLights, for: "holidayLights") } }
    @Published var automaticGifts: Bool { didSet { save(automaticGifts, for: "automaticGifts") } }
    @Published var ambientMusic: Bool {
        didSet {
            save(ambientMusic, for: "ambientMusic")
            WinterMusic.shared.setEnabled(ambientMusic)
        }
    }
    @Published var windowSnow: Bool { didSet { save(windowSnow, for: "windowSnow") } }
    @Published var dockSnow: Bool { didSet { save(dockSnow, for: "dockSnow") } }
    @Published var shakeWindows: Bool { didSet { save(shakeWindows, for: "shakeWindows") } }
    @Published var quietMotion: Bool { didSet { save(quietMotion, for: "quietMotion") } }

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            "enabled": true, "wind": 0.22, "cursorWind": true, "cursorStrength": 0.65,
            "holidayLights": true, "automaticGifts": true, "ambientMusic": true, "windowSnow": true, "dockSnow": true, "shakeWindows": true,
            "quietMotion": NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        ])
        enabled = defaults.bool(forKey: "enabled")
        let previousIntensity: Double
        switch defaults.string(forKey: "snowfall") {
        case "Flurry": previousIntensity = 0.24
        case "Storm": previousIntensity = 1
        default: previousIntensity = 0.55
        }
        intensity = min(1, max(0, (defaults.object(forKey: "intensity") as? Double) ?? previousIntensity))
        direction = SnowDirection(rawValue: defaults.string(forKey: "direction") ?? "") ?? .right
        layer = SnowLayer(rawValue: defaults.string(forKey: "layer") ?? "") ?? .front
        wind = min(1, max(0, defaults.double(forKey: "wind")))
        cursorWind = defaults.bool(forKey: "cursorWind")
        cursorStrength = min(1, max(0, defaults.double(forKey: "cursorStrength")))
        holidayLights = defaults.bool(forKey: "holidayLights")
        automaticGifts = defaults.bool(forKey: "automaticGifts")
        ambientMusic = defaults.bool(forKey: "ambientMusic")
        windowSnow = defaults.bool(forKey: "windowSnow")
        dockSnow = defaults.bool(forKey: "dockSnow")
        shakeWindows = defaults.bool(forKey: "shakeWindows")
        quietMotion = defaults.bool(forKey: "quietMotion")
        WinterMusic.shared.setEnabled(ambientMusic)
    }

    private func save(_ value: Any, for key: String) {
        defaults.set(value, forKey: key)
    }
}
