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
    @Published private(set) var canRestore = false
    @Published private(set) var message: String?
    private var previews: [WinterWallpaper: NSImage] = [:]
    private let workspace = NSWorkspace.shared
    private let defaults = UserDefaults.standard
    private let backupKey = "originalDesktopWallpapers"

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

    func refresh() {
        let screens = NSScreen.screens
        let currentWallpapers = screens.map { screen in
            managedWallpaper(at: workspace.desktopImageURL(for: screen))
        }
        let first = currentWallpapers.first ?? nil
        selection = currentWallpapers.allSatisfy { $0 == first } ? first : nil

        let backups = readBackups()
        canRestore = zip(screens, currentWallpapers).contains { screen, wallpaper in
            wallpaper != nil && backups[displayKey(screen)] != nil
        }
    }

    func apply(_ wallpaper: WinterWallpaper) {
        message = nil
        do {
            let destination = try install(wallpaper)
            var backups = readBackups()
            var failures = 0
            for screen in NSScreen.screens {
                let key = displayKey(screen)
                let original = workspace.desktopImageURL(for: screen)
                let originalOptions = workspace.desktopImageOptions(for: screen) ?? [:]
                do {
                    try workspace.setDesktopImageURL(destination, for: screen, options: [
                        .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                        .allowClipping: true
                    ])
                    if managedWallpaper(at: original) == nil {
                        backups[key] = original.map { WallpaperBackup(url: $0, options: originalOptions) }
                    }
                } catch {
                    failures += 1
                }
            }
            saveBackups(backups)
            refresh()
            if failures > 0 { message = "macOS couldn’t change the wallpaper on \(failures) display(s)." }
        } catch {
            message = "MacSnow couldn’t load this wallpaper."
        }
    }

    func restore() {
        message = nil
        var backups = readBackups()
        var failures = 0
        for screen in NSScreen.screens {
            let key = displayKey(screen)
            guard managedWallpaper(at: workspace.desktopImageURL(for: screen)) != nil,
                  let original = backups[key] else { continue }
            do {
                try workspace.setDesktopImageURL(original.url, for: screen, options: original.options)
                backups.removeValue(forKey: key)
            } catch {
                failures += 1
            }
        }
        saveBackups(backups)
        refresh()
        if failures > 0 { message = "macOS couldn’t restore the wallpaper on \(failures) display(s)." }
    }

    private func install(_ wallpaper: WinterWallpaper) throws -> URL {
        guard let source = wallpaper.imageURL else { throw CocoaError(.fileNoSuchFile) }
        let destination = try storageDirectory().appendingPathComponent(source.lastPathComponent)
        let manager = FileManager.default
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: destination.path) {
            try manager.copyItem(at: source, to: destination)
        }
        return destination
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

    init(url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any]) {
        self.url = url
        scaling = (options[.imageScaling] as? NSNumber)?.uintValue
        clipping = (options[.allowClipping] as? NSNumber)?.boolValue
        if let color = (options[.fillColor] as? NSColor)?.usingColorSpace(.sRGB) {
            fill = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
        } else {
            fill = nil
        }
    }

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
