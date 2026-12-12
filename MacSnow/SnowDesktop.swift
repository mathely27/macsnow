import AppKit
import Combine
import SpriteKit

struct SnowLedge {
    let id: CGWindowID
    let frame: CGRect
    let spans: [ClosedRange<CGFloat>]
    let isDock: Bool
}

@MainActor
final class SnowDesktop {
    static let shared = SnowDesktop()
    private var displays: [SnowDisplay] = []
    private var settings: SnowSettings?
    private var timer: Timer?
    private var observers: [AnyCancellable] = []

    func start(settings: SnowSettings) {
        guard self.settings == nil else { return }
        self.settings = settings
        rebuildDisplays()
        scanWindows()

        settings.objectWillChange
            .sink { [weak self] in
                Task { @MainActor in self?.settingsChanged() }
            }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.rebuildDisplays()
                    self?.scanWindows()
                }
            }
            .store(in: &observers)
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor in self?.scanWindows() }
                }
                .store(in: &observers)
        }
        settingsChanged()
    }

    func perform(_ action: SnowAction) {
        guard settings?.enabled == true else { return }

        if action == .shake {
            for display in displays { display.scene.perform(action) }
            return
        }

        let mouse = NSEvent.mouseLocation
        let display = displays.first { $0.screen.frame.contains(mouse) } ?? displays.first
        display?.scene.perform(action)
    }

    private func settingsChanged() {
        guard let settings else { return }
        for display in displays { display.scene.apply(settings) }
        if settings.enabled && timer == nil {
            scanWindows()
            let timer = Timer(timeInterval: 0.16, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.scanWindows() }
            }
            timer.tolerance = 0.03
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !settings.enabled {
            timer?.invalidate()
            timer = nil
        }
    }

    private func rebuildDisplays() {
        displays.forEach { $0.panel.close() }
        displays = NSScreen.screens.map(SnowDisplay.init)
        if let settings {
            for display in displays { display.scene.apply(settings) }
        }
    }

    private func scanWindows() {
        guard let settings, settings.enabled else { return }
        guard settings.windowSnow || settings.dockSnow else {
            for display in displays { display.scene.setLedges([]) }
            return
        }

        guard let entries = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        let windows = entries.compactMap { DesktopWindow(entry: $0, desktopTop: primary.frame.maxY) }
        let normalWindows = windows.filter {
            $0.pid != pid && $0.layer == 0 && $0.width >= 70 && $0.height >= 55
                && !["Dock", "Window Server", "Control Center", "Notification Center"].contains($0.owner)
        }
        let dockWindows = windows.filter { $0.owner == "Dock" && $0.layer >= 15 && $0.layer <= 24 }
        let dockPreferences = UserDefaults(suiteName: "com.apple.dock")

        for display in displays {
            let frame = display.panel.frame
            var ledges: [SnowLedge] = []
            if settings.windowSnow {
                var foreground: [CGRect] = []
                for window in normalWindows where frame.intersects(window.frame) {
                    let top = window.frame.maxY
                    let left = max(frame.minX, window.frame.minX + 2)
                    let right = min(frame.maxX, window.frame.maxX - 2)
                    if right - left >= 95, window.height >= 100,
                       top >= frame.minY + 12, top <= frame.maxY - 5 {
                        let visible = visibleSpans(left...right, at: top, behind: foreground)
                        if !visible.isEmpty {
                            let local = window.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                            ledges.append(SnowLedge(id: window.id, frame: local, spans: visible.map {
                                ($0.lowerBound - window.frame.minX)...($0.upperBound - window.frame.minX)
                            }, isDock: false))
                        }
                    }
                    foreground.append(window.frame)
                }
            }

            if settings.dockSnow,
               let dockFrame = dockFrame(on: display.screen, candidates: dockWindows, preferences: dockPreferences) {
                let local = dockFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                ledges.append(SnowLedge(id: 0, frame: local, spans: [4...(max(4, local.width - 4))], isDock: true))
            }
            display.scene.setLedges(ledges)
        }
    }

    private func visibleSpans(
        _ initial: ClosedRange<CGFloat>, at top: CGFloat, behind foreground: [CGRect]
    ) -> [ClosedRange<CGFloat>] {
        var spans = [initial]
        for cover in foreground where cover.minY < top + 11 && cover.maxY > top - 2 {
            spans = spans.flatMap { span in
                guard cover.maxX > span.lowerBound && cover.minX < span.upperBound else { return [span] }
                var uncovered: [ClosedRange<CGFloat>] = []
                if cover.minX > span.lowerBound + 19 { uncovered.append(span.lowerBound...cover.minX) }
                if cover.maxX < span.upperBound - 19 { uncovered.append(cover.maxX...span.upperBound) }
                return uncovered
            }
            if spans.isEmpty { break }
        }
        return spans
    }

    private func dockFrame(
        on screen: NSScreen, candidates: [DesktopWindow], preferences: UserDefaults?
    ) -> CGRect? {
        let bounds = screen.frame
        let visible = screen.visibleFrame
        let bottomInset = visible.minY - bounds.minY
        let autoHide = preferences?.bool(forKey: "autohide") ?? false
        guard bottomInset > 15 || autoHide else { return nil }
        if autoHide, (preferences?.string(forKey: "orientation") ?? "bottom") != "bottom" { return nil }
        if let actual = candidates.map(\.frame).filter({
            $0.width > 100 && $0.width <= bounds.width + 1 && $0.height > 23 && $0.height < 155
                && bounds.insetBy(dx: -1, dy: -1).contains($0)
                && abs($0.minY - bounds.minY) < 14
        }).min(by: { $0.height < $1.height }) {
            return actual
        }
        guard bottomInset > 15 else { return nil }

        let apps = preferences?.array(forKey: "persistent-apps")?.count ?? 10
        let others = preferences?.array(forKey: "persistent-others")?.count ?? 1
        let recent = preferences?.array(forKey: "recent-apps")?.count ?? 0
        let tile = max(22, bottomInset - 16)
        let width = min(bounds.width - 24, tile * CGFloat(apps + others + recent + 1) + 38)
        return CGRect(x: bounds.midX - width / 2, y: bounds.minY + 3,
                      width: width, height: max(15, bottomInset - 6))
    }
}

private struct DesktopWindow {
    let id: CGWindowID
    let pid: pid_t
    let owner: String
    let layer: Int
    let frame: CGRect

    var width: CGFloat { frame.width }
    var height: CGFloat { frame.height }

    init?(entry: [String: Any], desktopTop: CGFloat) {
        guard let id = entry[kCGWindowNumber as String] as? CGWindowID,
              let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
              let owner = entry[kCGWindowOwnerName as String] as? String,
              let layer = entry[kCGWindowLayer as String] as? Int,
              let dictionary = entry[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: dictionary),
              !rect.isEmpty, (entry[kCGWindowAlpha as String] as? CGFloat ?? 1) > 0.05 else { return nil }
        self.id = id
        self.pid = pid
        self.owner = owner
        self.layer = layer
        frame = CGRect(x: rect.minX, y: desktopTop - rect.maxY, width: rect.width, height: rect.height)
    }
}

@MainActor
private final class SnowDisplay {
    let screen: NSScreen
    let panel: OverlayPanel
    let scene: SnowScene

    init(screen: NSScreen) {
        self.screen = screen
        var frame = screen.frame
        // Leave the menu bar and camera housing unobstructed.
        let maxY = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        frame.size.height = max(1, maxY - frame.minY)

        panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false, screen: screen)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = SKView(frame: CGRect(origin: .zero, size: frame.size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 60
        view.shouldCullNonVisibleNodes = true

        scene = SnowScene(size: frame.size)
        scene.scaleMode = .resizeFill
        panel.contentView = view
        view.presentScene(scene)
        panel.orderFrontRegardless()
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
