import AppKit
import ImageIO

enum WinterWallpaper: String, CaseIterable, Identifiable {
    case goldenVillage = "GoldenVillage"
    case crystalMorning = "CrystalMorning"
    case starlitAlps = "StarlitAlps"
    case lanternLane = "LanternLane"
    case winterAurora = "WinterAurora"
    case moonlitChalet = "MoonlitChalet"
    case sugarplumVillage = "SugarplumVillage"
    case sapphireLake = "SapphireLake"
    case holidaySquare = "HolidaySquare"
    case frostedPines = "FrostedPines"
    case gingerbreadGlow = "GingerbreadGlow"
    case midnightTrain = "MidnightTrain"

    var id: Self { self }

    var title: String {
        switch self {
        case .goldenVillage: "Golden Village"
        case .crystalMorning: "Crystal Morning"
        case .starlitAlps: "Starlit Alps"
        case .lanternLane: "Lantern Lane"
        case .winterAurora: "Winter Aurora"
        case .moonlitChalet: "Moonlit Chalet"
        case .sugarplumVillage: "Sugarplum Village"
        case .sapphireLake: "Sapphire Lake"
        case .holidaySquare: "Holiday Square"
        case .frostedPines: "Frosted Pines"
        case .gingerbreadGlow: "Gingerbread Glow"
        case .midnightTrain: "Midnight Train"
        }
    }

    var imageURL: URL? {
        Bundle.main.url(forResource: rawValue, withExtension: "jpg", subdirectory: "WinterArt")
    }
}

@MainActor
final class WinterWallpapers: ObservableObject {
    static let shared = WinterWallpapers()

    @Published private(set) var selection: WinterWallpaper?
    private var previews: [WinterWallpaper: NSImage] = [:]
    private var loadedWallpaper: (theme: WinterWallpaper, image: CGImage)?
    private let workspace = NSWorkspace.shared
    private let defaults = UserDefaults.standard
    private let backupKey = "originalDesktopWallpapers"
    private let selectionKey = "selectedMacSnowWallpaper"

    private init() {
        if let stored = defaults.string(forKey: selectionKey) {
            selection = WinterWallpaper(rawValue: stored)
        } else if let screen = NSScreen.main {
            selection = managedWallpaper(at: workspace.desktopImageURL(for: screen))
            defaults.set(selection?.rawValue ?? "", forKey: selectionKey)
        }
    }

    func preview(for wallpaper: WinterWallpaper) -> NSImage? {
        if let cached = previews[wallpaper] { return cached }
        guard let url = wallpaper.imageURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 420
              ] as CFDictionary) else { return nil }
        let preview = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        previews[wallpaper] = preview
        return preview
    }

    func apply(_ wallpaper: WinterWallpaper) {
        defaults.set(wallpaper.rawValue, forKey: selectionKey)
        selection = wallpaper
    }

    func restore() {
        defaults.set("", forKey: selectionKey)
        selection = nil
        restoreLegacyWallpapers()
    }

    func desktopImage(for wallpaper: WinterWallpaper) -> CGImage? {
        if let loadedWallpaper, loadedWallpaper.theme == wallpaper { return loadedWallpaper.image }
        guard let url = wallpaper.imageURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        loadedWallpaper = (wallpaper, image)
        return image
    }

    // Earlier versions used the system wallpaper API. Restore any originals they saved.
    func restoreLegacyWallpapers() {
        var backups = readBackups()
        guard !backups.isEmpty else { return }
        var changed = false
        for screen in NSScreen.screens {
            let key = displayKey(screen)
            guard managedWallpaper(at: workspace.desktopImageURL(for: screen)) != nil,
                  let original = backups[key] else { continue }
            do {
                try workspace.setDesktopImageURL(original.url, for: screen, options: original.options)
                backups.removeValue(forKey: key)
                changed = true
            } catch {
                // Keep the saved original so the next desktop change can retry.
            }
        }
        if changed { saveBackups(backups) }
    }

    private func storageDirectory() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: false)
            .appendingPathComponent("MacSnow/Wallpapers", isDirectory: true)
    }

    private func managedWallpaper(at url: URL?) -> WinterWallpaper? {
        guard let url, let directory = try? storageDirectory(),
              url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else {
            return nil
        }
        return WinterWallpaper(rawValue: url.deletingPathExtension().lastPathComponent)
    }

    private func displayKey(_ screen: NSScreen) -> String {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        if let number,
           let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() {
            return CFUUIDCreateString(nil, uuid) as String
        }
        return screen.localizedName
    }

    private func readBackups() -> [String: WallpaperBackup] {
        guard let data = defaults.data(forKey: backupKey),
              let backups = try? JSONDecoder().decode([String: WallpaperBackup].self, from: data) else { return [:] }
        return backups
    }

    private func saveBackups(_ backups: [String: WallpaperBackup]) {
        if let data = try? JSONEncoder().encode(backups) { defaults.set(data, forKey: backupKey) }
    }
}

private struct WallpaperBackup: Codable {
    let url: URL
    let scaling: UInt?
    let clipping: Bool?
    let fill: [CGFloat]?

    var options: [NSWorkspace.DesktopImageOptionKey: Any] {
        var result: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        if let scaling { result[.imageScaling] = scaling }
        if let clipping { result[.allowClipping] = clipping }
        if let fill, fill.count == 4 {
            result[.fillColor] = NSColor(srgbRed: fill[0], green: fill[1], blue: fill[2], alpha: fill[3])
        }
        return result
    }
}
