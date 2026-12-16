import AppKit
import Combine
import SpriteKit

struct SnowLedge: Equatable {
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
    private var wallpaper: WinterWallpaper?
    private var lastWindowScan: TimeInterval = 0
    private var windowScan: Task<Void, Never>?
    private let dockPreferences = UserDefaults(suiteName: "com.apple.dock")
    private var gesture = WindowShakeGesture()
    private var knownWindows: [DesktopWindow] = []
    private var dragBaseline: [DesktopWindow] = []
    private var draggedWindow: CGWindowID?
    private var observers: [AnyCancellable] = []

    func start(settings: SnowSettings) {
        guard self.settings == nil else { return }
        self.settings = settings
        let wallpapers = WinterWallpapers.shared
        wallpapers.restoreLegacyWallpapers()
        wallpaper = wallpapers.selection
        wallpapers.$selection.removeDuplicates().dropFirst()
            .sink { [weak self] theme in
                MainActor.assumeIsolated {
                    self?.wallpaper = theme
                    self?.updateWallpapers()
                }
            }
            .store(in: &observers)
        rebuildDisplays()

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
                    Task { @MainActor in
                        guard let self, self.settings != nil else { return }
                        // A scan from the previous Space can still contain the old Dock.
                        self.cancelWindowScan()
                        self.displays.forEach { $0.scene.hideDock() }
                        WinterWallpapers.shared.restoreLegacyWallpapers()
                        self.scanWindows()
                    }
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
        let display: SnowDisplay?
        if action == .snowman || action == .tree {
            // Decorations deliberately land on a different random desktop/window
            // ledge over time instead of always using the Dock or mouse display.
            display = displays.randomElement()
        } else {
            display = displays.first { $0.screen.frame.contains(mouse) } ?? displays.first
        }
        display?.scene.perform(action)
    }

    private func settingsChanged() {
        guard let settings else { return }
        for display in displays {
            display.apply(settings)
        }
        updateWallpapers()
        if settings.enabled && timer == nil {
            scanWindows()
            let timer = Timer(timeInterval: 1.0 / 40, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateDesktop() }
            }
            timer.tolerance = 0.006
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !settings.enabled {
            cancelWindowScan()
            timer?.invalidate()
            timer = nil
            gesture = WindowShakeGesture()
            draggedWindow = nil
        }
    }

    private func updateDesktop() {
        let now = ProcessInfo.processInfo.systemUptime
        let pointer = NSEvent.mouseLocation
        let isDragging = NSEvent.pressedMouseButtons & 1 != 0
        let tracksShake = settings?.shakeWindows == true && settings?.windowSnow == true
        if tracksShake && isDragging && gesture.start == nil {
            dragBaseline = knownWindows
            draggedWindow = nil
        }
        if tracksShake && (isDragging || gesture.start != nil) {
            gesture.sample(pointer, at: now)
        }

        let fastScan = tracksShake && gesture.start != nil
        if now - lastWindowScan >= (fastScan ? 0.045 : 0.18) { scanWindows() }
        if tracksShake, let draggedWindow, let kick = gesture.takeShake(at: now) {
            for display in displays { display.scene.shakeWindow(draggedWindow, kick: kick) }
        }
        if !tracksShake || !isDragging {
            gesture = WindowShakeGesture()
            draggedWindow = nil
        }
        let pointerCovered = settings?.layer == .behind && knownWindows.contains { $0.frame.contains(pointer) }
        for display in displays {
            let overSnowball = display.updateSnowballControl(at: pointer, blocked: pointerCovered, buttonPressed: isDragging, time: now)
            if pointerCovered || overSnowball || (isDragging && !display.removeButtonContains(pointer)) {
                display.hideRemoveButton()
            } else {
                display.updateDecorationHover(at: pointer)
            }
        }
    }

    private func rebuildDisplays() {
        guard let settings else { return }
        cancelWindowScan()
        closeDisplays()
        displays = NSScreen.screens.map(SnowDisplay.init)
        displays.forEach { $0.apply(settings) }
        updateWallpapers()
    }

    private func updateWallpapers() {
        let theme = settings?.enabled == true ? wallpaper : nil
        for display in displays { display.setWallpaper(theme) }
    }

    func stop() {
        guard settings != nil else { return }
        // Invalidate queued settings changes before closing any windows.
        settings = nil
        observers.removeAll()
        cancelWindowScan()
        timer?.invalidate()
        timer = nil
        closeDisplays()
        WinterWallpapers.shared.restoreLegacyWallpapers()
    }

    private func closeDisplays() {
        // Hide every screen before releasing any one screen's SpriteKit resources.
        displays.forEach { $0.hideOverlay() }
        displays.forEach { $0.close() }
        displays.removeAll()
    }

    private func cancelWindowScan() {
        windowScan?.cancel()
        windowScan = nil
    }

    private func scanWindows() {
        guard let settings, settings.enabled else { return }
        lastWindowScan = ProcessInfo.processInfo.systemUptime
        guard settings.windowSnow || settings.dockSnow || settings.automaticGifts || settings.layer == .behind else {
            for display in displays {
                display.scene.setLedges([])
                display.scene.setDockTarget(nil)
            }
            return
        }

        // Keep at most one query in flight, even if WindowServer is busy.
        guard windowScan == nil, let desktopTop = NSScreen.screens.first?.frame.maxY else { return }
        windowScan = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                WindowSnapshot(desktopTop: desktopTop)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.windowScan = nil
            if let snapshot { self.apply(snapshot) }
        }
    }

    private func apply(_ snapshot: WindowSnapshot) {
        guard let settings, settings.enabled else { return }
        let normalWindows = snapshot.windows
        knownWindows = normalWindows
        if let press = gesture.start, draggedWindow == nil {
            draggedWindow = movedWindow(under: press, now: normalWindows)
        }
        let dockWindows = snapshot.docks
        let detectedDocks = displays.map {
            dockFrame(on: $0.screen, candidates: dockWindows, windows: normalWindows)
        }

        for (index, display) in displays.enumerated() {
            let frame = display.panel.frame
            var ledges: [SnowLedge] = []
            if settings.windowSnow {
                var foreground: [CGRect] = []
                for window in normalWindows where frame.intersects(window.frame) {
                    let top = window.frame.maxY
                    let left = max(frame.minX, window.frame.minX + 2)
                    let right = min(frame.maxX, window.frame.maxX - 2)
                    if right - left >= 95, window.height >= 100,
                       top >= frame.minY + 12, top <= frame.maxY + 1 {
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

            let localDock = detectedDocks[index]?.offsetBy(dx: -frame.minX, dy: -frame.minY)
            if settings.dockSnow, let localDock {
                ledges.append(SnowLedge(id: 0, frame: localDock,
                                       spans: [4...(max(4, localDock.width - 4))], isDock: true))
            }
            display.scene.setLedges(ledges)
            display.scene.setDockTarget(localDock)
        }
    }

    private func movedWindow(under press: CGPoint, now: [DesktopWindow]) -> CGWindowID? {
        for original in dragBaseline where original.frame.insetBy(dx: -3, dy: -3).contains(press) {
            guard let current = now.first(where: { $0.id == original.id }) else { continue }
            let moved = hypot(current.frame.minX - original.frame.minX, current.frame.minY - original.frame.minY)
            let resized = abs(current.width - original.width) + abs(current.height - original.height)
            if moved >= 8, resized <= 4 { return current.id }
            // The first matching original window owns this part of the desktop.
            return nil
        }
        return nil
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

    static func coversDockArea(_ window: CGRect, on screen: CGRect) -> Bool {
        let overlap = window.intersection(screen)
        return !overlap.isNull && overlap.minY <= screen.minY + 2
            && overlap.width >= screen.width * 0.95 && overlap.height >= screen.height * 0.90
    }

    private func dockFrame(
        on screen: NSScreen, candidates: [DesktopWindow], windows: [DesktopWindow]
    ) -> CGRect? {
        let bounds = screen.frame
        let visible = screen.visibleFrame
        let bottomInset = visible.minY - bounds.minY
        let preferences = dockPreferences
        guard (preferences?.string(forKey: "orientation") ?? "bottom") == "bottom" else { return nil }
        // During Space transitions both the reserved inset and a Dock backing
        // window can outlive the visible Dock. Require a reveal in fullscreen.
        let fullscreen = windows.contains { Self.coversDockArea($0.frame, on: bounds) }
        if let actual = candidates.map(\.frame).filter({
            $0.width > 100 && $0.width <= bounds.width + 1 && $0.height > 23 && $0.height < 155
                && bounds.insetBy(dx: -1, dy: -1).contains($0)
                && abs($0.minY - bounds.minY) < 14
        }).min(by: { $0.height < $1.height }) {
            return !fullscreen || actual.contains(NSEvent.mouseLocation) ? actual : nil
        }
        guard !fullscreen, bottomInset > 15, preferences?.bool(forKey: "autohide") != true else { return nil }

        let apps = preferences?.array(forKey: "persistent-apps")?.count ?? 10
        let others = preferences?.array(forKey: "persistent-others")?.count ?? 1
        let recent = preferences?.array(forKey: "recent-apps")?.count ?? 0
        let tile = max(22, bottomInset - 16)
        let width = min(bounds.width - 24, tile * CGFloat(apps + others + recent + 1) + 38)
        return CGRect(x: bounds.midX - width / 2, y: bounds.minY + 3,
                      width: width, height: max(15, bottomInset - 6))
    }
}

struct WindowShakeGesture {
    private(set) var start: CGPoint?
    private var axis = CGVector.zero
    private var extreme: CGFloat = 0
    private var direction: CGFloat = 1
    private var lastTurn: TimeInterval = 0
    private var turns = 0
    private var pending: (time: TimeInterval, kick: CGFloat)?
    private var lastShake = -TimeInterval.infinity

    mutating func sample(_ point: CGPoint, at time: TimeInterval) {
        guard let start else {
            self.start = point
            return
        }
        let dx = point.x - start.x
        let dy = point.y - start.y
        if axis == .zero {
            let distance = hypot(dx, dy)
            guard distance >= 11 else { return }
            axis = CGVector(dx: dx / distance, dy: dy / distance)
            extreme = distance
            return
        }
        let position = dx * axis.dx + dy * axis.dy
        let progress = (position - extreme) * direction
        if progress > 0 {
            extreme = position
            return
        }
        guard progress < -11 else { return }
        direction = -direction
        extreme = position
        turns = time - lastTurn <= 0.38 ? turns + 1 : 1
        lastTurn = time
        if turns >= 2, time - lastShake >= 0.35 {
            pending = (time, -direction * axis.dx * 44)
            turns = 0
        }
    }

    mutating func takeShake(at time: TimeInterval) -> CGFloat? {
        guard let pending else { return nil }
        self.pending = nil
        guard time - pending.time < 0.28 else { return nil }
        lastShake = time
        return pending.kick
    }
}

private struct WindowSnapshot: Sendable {
    var windows: [DesktopWindow] = []
    var docks: [DesktopWindow] = []

    init?(desktopTop: CGFloat) {
        guard let entries = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let pid = ProcessInfo.processInfo.processIdentifier
        for entry in entries {
            guard let window = DesktopWindow(entry: entry, desktopTop: desktopTop) else { continue }
            if window.owner == "Dock" {
                if (15...24).contains(window.layer) { docks.append(window) }
            } else if window.pid != pid, window.layer == 0, window.width >= 70, window.height >= 55,
                      !["Window Server", "Control Center", "Notification Center"].contains(window.owner) {
                windows.append(window)
            }
        }
    }
}

private struct DesktopWindow: Sendable {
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
private final class SnowDisplay: NSObject {
    let screen: NSScreen
    let panel: OverlayPanel
    let scene: SnowScene
    private weak var hoveredDecoration: WinterDecoration?
    private var isRemoveButtonVisible = false
    private let removeButtonSize: CGFloat = 20
    private var snowLayer: SnowLayer = .front
    private var wallpaperPanel: OverlayPanel?
    private var wallpaperTheme: WinterWallpaper?
    private var lastSnowballSample: (point: CGPoint, time: TimeInterval)?
    private var protectDrop = false
    private weak var hoveredBall: SnowballPile?
    private var isBallControlVisible = false
    private var draggingBall: SnowballPile?
    private var grabOffset = CGPoint.zero
    private var grabPoint = CGPoint.zero
    private var movedBall = false

    private lazy var snowballProxy: SnowballDragView = {
        let view = SnowballDragView()
        view.onDown = { [weak self] in self?.beginSnowballDrag() }
        view.onDrag = { [weak self] in self?.moveSnowballDrag() }
        view.onUp = { [weak self] in self?.finishSnowballDrag() }
        return view
    }()

    private lazy var snowballPanel: OverlayPanel = {
        let panel = OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                                 defer: false, screen: screen)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: self.panel.level.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = false
        panel.contentView = snowballProxy
        return panel
    }()

    private lazy var removeButton: NSButton = {
        let button = DecorationRemoveButton(
            frame: CGRect(x: 0, y: 0, width: removeButtonSize, height: removeButtonSize)
        )
        button.target = self
        button.action = #selector(removeHoveredDecoration)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
        button.contentTintColor = .white
        button.wantsLayer = true
        button.layer?.cornerRadius = removeButtonSize / 2
        button.layer?.backgroundColor = NSColor(calibratedRed: 0.09, green: 0.17, blue: 0.25, alpha: 0.96).cgColor
        button.layer?.borderWidth = 1
        button.layer?.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
        return button
    }()

    // Only this small panel accepts clicks. The scene window stays click-through.
    private lazy var removePanel: OverlayPanel = {
        let frame = CGRect(x: 0, y: 0, width: removeButtonSize, height: removeButtonSize)
        let panel = OverlayPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false, screen: screen)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: self.panel.level.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = removeButton
        return panel
    }()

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
        panel.isRestorable = false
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
        super.init()
        scene.scaleMode = .resizeFill
        panel.contentView = view
        view.presentScene(scene)
    }

    func setWallpaper(_ theme: WinterWallpaper?) {
        guard theme != wallpaperTheme else { return }
        guard let theme, let image = WinterWallpapers.shared.desktopImage(for: theme) else {
            wallpaperPanel?.close()
            wallpaperPanel = nil
            wallpaperTheme = nil
            return
        }
        let frame = screen.frame
        let background = wallpaperPanel ?? OverlayPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false, screen: screen
        )
        background.setFrame(frame, display: false)
        background.hasShadow = false
        background.isMovable = false
        background.ignoresMouseEvents = true
        background.hidesOnDeactivate = false
        background.isReleasedWhenClosed = false
        background.isRestorable = false
        background.animationBehavior = .none
        background.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        background.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 3)

        let picture = NSView(frame: CGRect(origin: .zero, size: frame.size))
        picture.wantsLayer = true
        picture.layer?.contents = image
        picture.layer?.contentsGravity = .resizeAspectFill
        picture.layer?.masksToBounds = true
        background.contentView = picture
        background.orderFrontRegardless()
        wallpaperPanel = background
        wallpaperTheme = theme
    }

    func apply(_ settings: SnowSettings) {
        if !settings.enabled {
            hideOverlay()
            scene.apply(settings)
            return
        }
        scene.apply(settings)
        guard snowLayer != settings.layer else {
            if !panel.isVisible { panel.orderFrontRegardless() }
            return
        }
        snowLayer = settings.layer
        hideRemoveButton()
        hideSnowballControl()
        switch settings.layer {
        case .front:
            panel.level = .floating
        case .behind:
            // Above the wallpaper and below Finder icons and ordinary application windows.
            let desktopIcons = CGWindowLevelForKey(.desktopIconWindow)
            panel.level = NSWindow.Level(rawValue: Int(desktopIcons) - 2)
        }
        let controlLevel = NSWindow.Level(rawValue: panel.level.rawValue + 1)
        removePanel.level = controlLevel
        snowballPanel.level = controlLevel
        panel.orderFrontRegardless()
    }

    func updateSnowballControl(at pointer: CGPoint, blocked: Bool, buttonPressed: Bool, time: TimeInterval) -> Bool {
        if draggingBall != nil {
            if buttonPressed { return true }
            finishSnowballDrag()
        }
        let frame = panel.frame
        guard !blocked, frame.contains(pointer), !buttonPressed else {
            lastSnowballSample = nil
            protectDrop = false
            hideSnowballControl()
            return false
        }
        let point = CGPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY)
        if !NSEvent.modifierFlags.contains(.option) {
            hideSnowballControl()
            // Let the pointer leave a freshly dropped stack without breaking it.
            if protectDrop {
                protectDrop = scene.snowball(at: point) != nil
                lastSnowballSample = nil
                return protectDrop
            }
            let previous = lastSnowballSample
            lastSnowballSample = (point, time)
            if let previous, time - previous.time < 0.12,
               hypot(point.x - previous.point.x, point.y - previous.point.y) < 500 {
                return scene.breakSnowballs(from: previous.point, to: point, elapsed: time - previous.time)
            }
            return scene.breakSnowballs(from: point, to: point, elapsed: 0)
        }

        lastSnowballSample = nil
        guard let target = scene.snowball(at: point) else {
            protectDrop = false
            hideSnowballControl()
            return false
        }
        hoveredBall = target.pile
        let area = CGRect(x: frame.minX + target.origin.x - 32, y: frame.minY + target.origin.y,
                          width: 64, height: target.pile.height)
        if snowballPanel.frame != area { snowballPanel.setFrame(area, display: false) }
        if !isBallControlVisible { snowballPanel.orderFrontRegardless() }
        isBallControlVisible = true
        return true
    }

    func hideSnowballControl() {
        if isBallControlVisible { snowballPanel.orderOut(nil) }
        isBallControlVisible = false
        hoveredBall = nil
    }

    private func beginSnowballDrag() {
        guard let pile = hoveredBall else { return }
        let pointer = NSEvent.mouseLocation
        grabOffset = CGPoint(x: pointer.x - snowballPanel.frame.midX,
                             y: pointer.y - snowballPanel.frame.minY)
        draggingBall = pile
        grabPoint = pointer
        movedBall = false
        NSCursor.closedHand.push()
    }

    private func moveSnowballDrag() {
        guard let pile = draggingBall else { return }
        let pointer = NSEvent.mouseLocation
        guard movedBall || hypot(pointer.x - grabPoint.x, pointer.y - grabPoint.y) > 3 else { return }
        movedBall = true
        scene.moveSnowball(pile, to: CGPoint(x: pointer.x - panel.frame.minX - grabOffset.x,
                                              y: pointer.y - panel.frame.minY - grabOffset.y))
    }

    private func finishSnowballDrag() {
        guard let pile = draggingBall else { return }
        moveSnowballDrag()
        if movedBall {
            scene.dropSnowball(pile)
            protectDrop = true
        }
        draggingBall = nil
        NSCursor.pop()
        hideSnowballControl()
    }

    func removeButtonContains(_ point: CGPoint) -> Bool {
        isRemoveButtonVisible && removePanel.frame.contains(point)
    }

    func updateDecorationHover(at pointer: CGPoint) {
        let frame = panel.frame
        guard frame.contains(pointer) else {
            hideRemoveButton()
            return
        }
        let point = CGPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY)
        let previous = hoveredDecoration.flatMap { scene.target(for: $0) }
        let target = (removeButtonContains(pointer) ? previous : nil) ?? scene.decoration(at: point)
        guard let target else {
            hideRemoveButton()
            return
        }

        let previousDecoration = hoveredDecoration
        let buttonOrigin = CGPoint(
            x: min(frame.maxX - removeButtonSize, frame.minX + target.bounds.maxX - 8),
            y: min(frame.maxY - removeButtonSize, frame.minY + target.bounds.maxY - 10)
        )
        if previousDecoration !== target.decoration {
            removeButton.setAccessibilityLabel(target.decoration.kind.removeTitle)
        }
        if removePanel.frame.origin != buttonOrigin { removePanel.setFrameOrigin(buttonOrigin) }
        if !isRemoveButtonVisible { removePanel.orderFrontRegardless() }
        isRemoveButtonVisible = true
        hoveredDecoration = target.decoration
    }

    func hideRemoveButton() {
        if isRemoveButtonVisible { removePanel.orderOut(nil) }
        isRemoveButtonVisible = false
        hoveredDecoration = nil
    }

    @objc private func removeHoveredDecoration() {
        if let decoration = hoveredDecoration { scene.removeDecoration(decoration) }
        hideRemoveButton()
    }

    func hideOverlay() {
        panel.orderOut(nil)
        scene.view?.isPaused = true
        finishSnowballDrag()
        lastSnowballSample = nil
        protectDrop = false
        hideSnowballControl()
        hideRemoveButton()
    }

    func close() {
        scene.removeAllActions()
        (panel.contentView as? SKView)?.presentScene(nil)
        panel.contentView = nil
        setWallpaper(nil)
        panel.close()
    }
}

private final class SnowballDragView: NSView {
    var onDown: (() -> Void)?
    var onDrag: (() -> Void)?
    var onUp: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onDown?() }
    override func mouseDragged(with event: NSEvent) { onDrag?() }
    override func mouseUp(with event: NSEvent) { onUp?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func draw(_ dirtyRect: NSRect) {
        // A nearly transparent patch gives the WindowServer a hit region above the snowball.
        NSColor.white.withAlphaComponent(0.025).setFill()
        let bottom = NSRect(x: bounds.midX - 30, y: 0, width: 60, height: 60)
        NSBezierPath(ovalIn: bottom).fill()
        if bounds.height > 65 {
            NSBezierPath(ovalIn: NSRect(x: bounds.midX - 25, y: 51, width: 46, height: 46)).fill()
        }
    }
}

private final class DecorationRemoveButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
