import AppKit
import SpriteKit

final class SnowScene: SKScene {
    private let weather = SKNode()
    private let surfaces = SKNode()
    private let effects = SKNode()
    private let floor = Bank(ledge: SnowLedge(
        id: 0, frame: CGRect(x: 0, y: 0, width: 1, height: 2), spans: [], isDock: false
    ), initialDepth: 0)
    private var fallingSnow: [FallingSnow] = []
    private var emitters: [SKEmitterNode] = []
    private var ledges: [CGWindowID: Bank] = [:]
    private var activeLedges: [SnowLedge] = []
    private var density: CGFloat = 1
    private var wind: CGFloat = 0.22
    private var reducedMotion = false
    private var shakeWindows = true
    private var enabled = true
    private var previousTime: TimeInterval?
    private var sceneTime: TimeInterval = 0
    private var lastRedraw: TimeInterval = 0

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = .clear
        weather.zPosition = 30
        surfaces.zPosition = 10
        effects.zPosition = 20
        addChild(weather)
        addChild(surfaces)
        addChild(effects)
        floor.node.zPosition = 0
        floor.spans = [0...size.width]
        surfaces.addChild(floor.node)
        makeWeather()
    }

    required init?(coder: NSCoder) { nil }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        floor.spans = [0...size.width]
        floor.redraw()
        layoutWeather()
    }

    func apply(_ settings: SnowSettings) {
        density = settings.snowfall.density
        wind = CGFloat(settings.wind)
        reducedMotion = settings.quietMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        shakeWindows = settings.shakeWindows && !reducedMotion
        let changed = enabled != settings.enabled
        enabled = settings.enabled
        view?.preferredFramesPerSecond = reducedMotion ? 30 : 60
        layoutWeather()
        if changed {
            removeAction(forKey: "visibility")
            view?.isPaused = false
            let fade = SKAction.fadeAlpha(to: enabled ? 1 : 0, duration: reducedMotion ? 0.16 : 0.42)
            fade.timingMode = .easeInEaseOut
            run(.sequence([fade, .run { [weak self] in
                guard let self, !self.enabled else { return }
                self.view?.isPaused = true
                self.previousTime = nil
            }]), withKey: "visibility")
        }
        if !settings.windowSnow || !settings.dockSnow {
            setLedges(activeLedges.filter { $0.isDock ? settings.dockSnow : settings.windowSnow })
        }
    }

    private func makeWeather() {
        for layer in 0..<3 {
            let emitter = SKEmitterNode()
            emitter.particleTexture = layer == 1 ? SnowArtwork.flake : SnowArtwork.powder
            emitter.particleBlendMode = .alpha
            emitter.particleColorBlendFactor = 0
            emitter.particleLifetimeRange = 2
            emitter.particlePositionRange = CGVector(dx: 0, dy: 55)
            emitter.emissionAngle = -.pi / 2
            emitter.emissionAngleRange = 0.30
            emitter.particleSpeed = [40, 69, 108][layer]
            emitter.particleSpeedRange = [23, 38, 65][layer]
            emitter.particleRotationRange = .pi * 2
            emitter.particleRotationSpeed = [-0.7, 1.15, -0.83][layer]
            emitter.particleScale = [0.075, 0.14, 0.30][layer]
            emitter.particleScaleRange = [0.08, 0.17, 0.34][layer]
            emitter.particleAlphaSequence = SKKeyframeSequence(
                keyframeValues: [0, [0.43, 0.78, 0.64][layer], [0.31, 0.68, 0.52][layer], 0],
                times: [0, 0.05, 0.87, 1]
            )
            weather.addChild(emitter)
            emitters.append(emitter)
        }
        layoutWeather()
        for emitter in emitters { emitter.advanceSimulationTime(emitter.particleLifetime * 0.84) }
    }

    private func layoutWeather() {
        let area = min(1.9, max(0.48, size.width * size.height / 1_450_000))
        for (layer, emitter) in emitters.enumerated() {
            emitter.position = CGPoint(x: size.width / 2 - 55, y: size.height + 20)
            emitter.particlePositionRange.dx = size.width + 340
            emitter.particleLifetime = min(36, max(10, size.height / emitter.particleSpeed + 5))
            emitter.particleBirthRate = [35, 23, 10][layer] * area * density * (reducedMotion ? 0.33 : 1)
            emitter.xAcceleration = reducedMotion ? 0 : wind * [2.3, 4.5, 8.0][layer]
        }
    }

    override func update(_ currentTime: TimeInterval) {
        let delta = min(max(currentTime - (previousTime ?? currentTime), 0), 0.1)
        previousTime = currentTime
        guard enabled else { return }
        sceneTime += delta

        if !reducedMotion {
            for (layer, emitter) in emitters.enumerated() {
                let gust = sin(sceneTime * 0.31 + Double(layer) * 0.82)
                emitter.xAcceleration = (wind * 0.85 + gust * 0.21) * [3.5, 6.0, 10.0][layer]
            }
        }

        advanceFallingSnow(by: delta)

        guard sceneTime - lastRedraw >= 0.08 else { return }
        let elapsed = min(sceneTime - lastRedraw, 0.12)
        lastRedraw = sceneTime
        for ledge in activeLedges {
            guard let bank = ledges[ledge.id] else { continue }
            let target = ledge.isDock ? 20.0 : 14.0
            let growth = elapsed * density * (ledge.isDock ? 0.45 : 0.34)
            bank.grow(by: growth, limit: target)
        }
        floor.redrawIfNeeded()
    }

    func setLedges(_ snapshots: [SnowLedge]) {
        let visibleIDs = Set(snapshots.map(\.id))
        for (id, bank) in ledges where !visibleIDs.contains(id) {
            bank.node.isHidden = true
        }
        let expired = ledges.filter { entry in
            !visibleIDs.contains(entry.key) && sceneTime - entry.value.lastSeen > 90
        }
        for (id, bank) in expired {
            bank.node.removeFromParent()
            ledges.removeValue(forKey: id)
        }

        activeLedges = snapshots
        var shaken: [(id: CGWindowID, bank: Bank, kick: CGFloat)] = []
        for snapshot in snapshots {
            let bank: Bank
            if let existing = ledges[snapshot.id] {
                bank = existing
            } else {
                bank = Bank(ledge: snapshot)
                surfaces.addChild(bank.node)
                ledges[snapshot.id] = bank
            }

            let nextPosition = CGPoint(x: snapshot.frame.minX, y: snapshot.frame.maxY - 1)
            if bank.node.position != nextPosition {
                let shift = CGVector(dx: nextPosition.x - bank.node.position.x,
                                     dy: nextPosition.y - bank.node.position.y)
                if shakeWindows && !snapshot.isDock && !bank.node.isHidden
                    && bank.detectShake(shift: shift, time: sceneTime) {
                    shaken.append((snapshot.id, bank, -shift.dx * 3))
                }
                bank.node.position = nextPosition
            }
            if bank.spans != snapshot.spans {
                bank.spans = snapshot.spans
                bank.redraw()
                bank.updateVisibility()
            }
            bank.lastSeen = sceneTime
            bank.node.isHidden = false
        }
        for (id, bank, kick) in shaken { dislodge(bank, id: id, kick: kick) }
    }

    func perform(_ action: SnowAction) {
        switch action {
        case .snowman:
            place(.snowman, artwork: SnowArtwork.snowman(reducedMotion: reducedMotion), fraction: 0.57)
        case .tree:
            place(.tree, artwork: SnowArtwork.tree(reducedMotion: reducedMotion), fraction: 0.29)
        case .gondola:
            gondola()
        case .delivery:
            deliver()
        case .plow:
            plow()
        case .shake:
            for ledge in activeLedges {
                if let bank = ledges[ledge.id] { dislodge(bank, id: ledge.id) }
            }
        }
    }

    private func place(_ kind: DecorationKind, artwork: SKNode, fraction: CGFloat) {
        let decoration = WinterDecoration(kind: kind, artwork: artwork)
        let width = kind.bounds.width + 18
        if let ledge = activeLedges.first(where: { $0.spans.contains { $0.upperBound - $0.lowerBound >= width } }),
           let bank = ledges[ledge.id],
           let span = ledge.spans.max(by: { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }) {
            decoration.position = CGPoint(x: span.lowerBound + (span.upperBound - span.lowerBound) * fraction, y: 3)
            bank.addDecoration(decoration)
        } else {
            decoration.position = CGPoint(x: size.width * (0.15 + 0.70 * fraction), y: 14)
            if effects.children.filter({ $0 is WinterDecoration }).count >= 8 {
                effects.children.first(where: { $0 is WinterDecoration })?.removeFromParent()
            }
            effects.addChild(decoration)
        }
    }

    func decoration(at point: CGPoint) -> DecorationTarget? {
        guard enabled else { return nil }
        let decorations = effects.children.reversed().compactMap { $0 as? WinterDecoration }
            + activeLedges.flatMap { ledges[$0.id]?.decorations ?? [] }
        return decorations.lazy.compactMap { self.target(for: $0) }.first {
            $0.bounds.insetBy(dx: -4, dy: -3).contains(point)
        }
    }

    func target(for decoration: WinterDecoration) -> DecorationTarget? {
        guard enabled, !decoration.isRemoving else { return nil }
        var ancestor: SKNode? = decoration
        while let node = ancestor {
            if node.isHidden { return nil }
            if node === self {
                let origin = decoration.convert(.zero, to: self)
                return DecorationTarget(decoration: decoration,
                                        bounds: decoration.kind.bounds.offsetBy(dx: origin.x, dy: origin.y))
            }
            ancestor = node.parent
        }
        return nil
    }

    func removeDecoration(_ decoration: WinterDecoration) {
        guard !decoration.isRemoving else { return }
        decoration.isRemoving = true
        let fade = SKAction.fadeOut(withDuration: reducedMotion ? 0.1 : 0.22)
        fade.timingMode = .easeOut
        decoration.run(.sequence([fade, .removeFromParent()]))
    }

    private func collisionSurfaces() -> [SnowLandingSurface] {
        activeLedges.compactMap { ledge in
            guard let bank = ledges[ledge.id] else { return nil }
            return SnowLandingSurface(id: ledge.id, origin: bank.node.position, spans: bank.spans)
        }
    }

    private func dislodge(_ bank: Bank, id: CGWindowID, kick: CGFloat = 0) {
        let releases = bank.releaseSnow()
        guard !releases.isEmpty else { return }
        let collisionSurfaces = collisionSurfaces()
        let origin = bank.node.position
        for release in releases {
            let start = CGPoint(x: origin.x + release.x, y: origin.y + release.depth)
            if reducedMotion || fallingSnow.count >= 240 {
                let ground = CGPoint(x: start.x, y: floor.node.position.y)
                let landing = SnowLandingSurface.hit(from: start, to: ground, below: origin.y,
                                                     excluding: id, surfaces: collisionSurfaces)
                deposit(release.amount, hit: landing, x: start.x)
                continue
            }

            let node = SKSpriteNode(texture: SnowArtwork.powder)
            let diameter = min(19, max(4, sqrt(release.amount) * 1.6))
            node.size = CGSize(width: diameter, height: diameter * CGFloat.random(in: 0.65...0.94))
            node.position = start
            node.alpha = CGFloat.random(in: 0.73...1)
            node.zRotation = CGFloat.random(in: -.pi ... .pi)
            effects.addChild(node)
            fallingSnow.append(FallingSnow(
                node: node, source: id, sourceY: origin.y, amount: release.amount,
                velocity: CGVector(dx: max(-115, min(115, kick)) + CGFloat.random(in: -37...37),
                                   dy: CGFloat.random(in: 32...89)),
                spin: CGFloat.random(in: -3.5...3.5)
            ))
        }
    }

    private func advanceFallingSnow(by delta: CGFloat) {
        guard !fallingSnow.isEmpty, delta > 0 else { return }
        let collisionSurfaces = collisionSurfaces()
        var survivors: [FallingSnow] = []
        survivors.reserveCapacity(fallingSnow.count)
        for var parcel in fallingSnow {
            let previous = parcel.node.position
            let drag = max(0, 1 - delta * 1.1)
            parcel.velocity.dx = parcel.velocity.dx * drag + wind * delta * 17
            parcel.velocity.dy -= 590 * delta
            let next = CGPoint(
                x: min(size.width - 2, max(2, previous.x + parcel.velocity.dx * delta)),
                y: previous.y + parcel.velocity.dy * delta
            )
            let hit = SnowLandingSurface.hit(from: previous, to: next, below: parcel.sourceY,
                                             excluding: parcel.source, surfaces: collisionSurfaces)
            if hit != nil || next.y <= floor.node.position.y {
                deposit(parcel.amount, hit: hit, x: next.x)
                parcel.node.removeFromParent()
            } else {
                parcel.node.position = next
                parcel.node.zRotation += parcel.spin * delta
                survivors.append(parcel)
            }
        }
        fallingSnow = survivors
    }

    private func deposit(_ amount: CGFloat, hit: SnowLandingSurface.Hit?, x: CGFloat) {
        if let hit, let bank = ledges[hit.id] {
            bank.deposit(amount, at: hit.localX)
        } else {
            floor.deposit(amount, at: x)
        }
    }

    private func plow() {
        guard effects.childNode(withName: "plow") == nil else { return }
        let ledge = activeLedges.first(where: \.isDock)
        let target = ledge?.frame ?? CGRect(x: size.width * 0.12, y: 0, width: size.width * 0.76, height: 10)
        guard !reducedMotion else {
            ledges[0]?.clearSnow()
            return
        }

        let truck = SnowArtwork.plow()
        truck.name = "plow"
        let y = target.maxY + 1
        truck.position = CGPoint(x: target.minX - 55, y: y)
        truck.setScale(0.83)
        effects.addChild(truck)

        let distance = target.width + 115
        let duration = TimeInterval(min(8, max(2.2, distance / 145)))
        let drive = SKAction.customAction(withDuration: duration) { [weak self] node, time in
            let progress = min(1, CGFloat(time) / duration)
            node.position = CGPoint(x: target.minX - 55 + distance * progress, y: y + sin(progress * 59) * 0.55)
            guard let bank = self?.ledges[0] else { return }
            bank.clearedThrough = node.position.x + 44 - bank.node.position.x
            bank.redraw()
        }
        truck.run(.sequence([drive, .fadeOut(withDuration: 0.24), .run { [weak self] in
            guard let bank = self?.ledges[0] else { return }
            bank.clearedThrough = nil
            bank.clearSnow()
        }, .removeFromParent()]))
    }

    private func gondola() {
        guard effects.childNode(withName: "gondola") == nil else { return }
        let width = size.width
        let height = size.height
        let ride = SKNode()
        ride.name = "gondola"
        let start = CGPoint(x: width * 0.16, y: height * 0.91)
        let end = CGPoint(x: width * 0.84, y: height * 0.63)
        func cablePosition(_ t: CGFloat) -> CGPoint {
            CGPoint(x: start.x + (end.x - start.x) * t,
                    y: start.y + (end.y - start.y) * t - sin(t * .pi) * min(68, height * 0.08))
        }

        let path = CGMutablePath()
        path.move(to: start)
        for i in 1...32 { path.addLine(to: cablePosition(CGFloat(i) / 32)) }
        let cable = SKShapeNode(path: path)
        cable.strokeColor = NSColor(calibratedRed: 0.84, green: 0.74, blue: 0.49, alpha: 0.83)
        cable.lineWidth = 1.35
        ride.addChild(cable)
        for station in [start, end] {
            let pulley = SKShapeNode(circleOfRadius: 4.5)
            pulley.position = station
            pulley.fillColor = .systemYellow
            pulley.strokeColor = .darkGray
            ride.addChild(pulley)
        }

        let car = SnowArtwork.gondola()
        car.position = cablePosition(reducedMotion ? 0.5 : 0)
        car.zPosition = 1
        ride.addChild(car)
        ride.alpha = 0
        effects.addChild(ride)
        let duration: CGFloat = reducedMotion ? 2 : 7
        let move = SKAction.customAction(withDuration: duration) { node, time in
            let t = min(1, time / duration)
            node.position = cablePosition(t * t * (3 - 2 * t))
            node.zRotation = sin(t * .pi * 5) * 0.045
        }
        if !reducedMotion { car.run(move) }
        ride.run(.sequence([.fadeIn(withDuration: 0.32), .wait(forDuration: duration - 0.12),
                            .fadeOut(withDuration: 0.45), .removeFromParent()]))
    }

    private func deliver() {
        guard effects.childNode(withName: "sleigh") == nil else { return }
        let dock = activeLedges.first(where: \.isDock)?.frame
        let target = CGPoint(x: dock?.midX ?? size.width * 0.57, y: (dock?.maxY ?? 12) + 3)
        let release = CGPoint(x: target.x, y: size.height * 0.74)
        if reducedMotion {
            dropGift(from: target, to: target)
            return
        }

        let sleigh = SnowArtwork.sleigh()
        sleigh.name = "sleigh"
        sleigh.position = CGPoint(x: size.width + 150, y: size.height * 0.79)
        effects.addChild(sleigh)
        let enter = SKAction.move(to: release, duration: max(1.3, (size.width - target.x) / 300))
        let leave = SKAction.move(to: CGPoint(x: -200, y: size.height * 0.82),
                                  duration: max(1.5, target.x / 265))
        sleigh.run(.sequence([enter, .run { [weak self] in self?.dropGift(from: release, to: target) },
                              leave, .removeFromParent()]))
    }

    private func dropGift(from start: CGPoint, to target: CGPoint) {
        effects.childNode(withName: "gift")?.removeFromParent()
        let gift = SnowArtwork.gift()
        gift.name = "gift"
        gift.position = start
        gift.zPosition = 2
        effects.addChild(gift)
        let fall = SKAction.move(to: target, duration: reducedMotion ? 0 : 1.24)
        fall.timingMode = .easeIn
        let tilt = SKAction.rotate(toAngle: 0.25, duration: reducedMotion ? 0 : 1.2)
        let land = SKAction.rotate(toAngle: 0, duration: 0.22)
        gift.run(.sequence([.group([fall, tilt]), land, .wait(forDuration: 16),
                            .fadeOut(withDuration: 0.5), .removeFromParent()]))
    }
}

enum DecorationKind {
    case snowman, tree

    var bounds: CGRect {
        switch self {
        case .snowman: CGRect(x: -33, y: 0, width: 66, height: 92)
        case .tree: CGRect(x: -32, y: 0, width: 64, height: 102)
        }
    }

    var removeTitle: String {
        switch self {
        case .snowman: "Remove snowman"
        case .tree: "Remove tree"
        }
    }
}

final class WinterDecoration: SKNode {
    let kind: DecorationKind
    var isRemoving = false

    init(kind: DecorationKind, artwork: SKNode) {
        self.kind = kind
        super.init()
        addChild(artwork)
    }

    required init?(coder: NSCoder) { nil }
}

struct DecorationTarget {
    let decoration: WinterDecoration
    let bounds: CGRect
}

private struct FallingSnow {
    let node: SKSpriteNode
    let source: CGWindowID
    let sourceY: CGFloat
    let amount: CGFloat
    var velocity: CGVector
    let spin: CGFloat
}

struct SnowLandingSurface {
    struct Hit {
        let id: CGWindowID
        let localX: CGFloat
    }

    let id: CGWindowID
    let origin: CGPoint
    let spans: [ClosedRange<CGFloat>]

    static func hit(from previous: CGPoint, to next: CGPoint, below sourceY: CGFloat,
                    excluding source: CGWindowID, surfaces: [SnowLandingSurface]) -> Hit? {
        guard next.y < previous.y else { return nil }
        var top = -CGFloat.infinity
        var hit: Hit?
        for surface in surfaces where surface.id != source && surface.origin.y < sourceY - 0.5 {
            let y = surface.origin.y
            guard y > top, y <= previous.y, y >= next.y else { continue }
            let progress = (previous.y - y) / (previous.y - next.y)
            let localX = previous.x + progress * (next.x - previous.x) - surface.origin.x
            guard surface.spans.contains(where: { $0.contains(localX) }) else { continue }
            top = y
            hit = Hit(id: surface.id, localX: localX)
        }
        return hit
    }
}

private final class Bank {
    private static let moundSpacing: CGFloat = 22
    let node = SKNode()
    private let crest = SKShapeNode()
    private let underside = SKShapeNode()
    private let highlight = SKShapeNode()
    private let props = SKNode()
    private let seed: CGFloat
    var spans: [ClosedRange<CGFloat>]
    private var depth: CGFloat
    private var drawnDepth: CGFloat = 0
    private var mounds: [Int: CGFloat] = [:]
    private var needsRedraw = false
    var decorations: [WinterDecoration] {
        props.children.reversed().compactMap { $0 as? WinterDecoration }
    }
    var lastSeen: TimeInterval = 0
    var clearedThrough: CGFloat?
    private var direction = CGVector.zero
    private var lastShift: TimeInterval = 0
    private var reversals: Int = 0

    init(ledge: SnowLedge, initialDepth: CGFloat = 3.2) {
        spans = ledge.spans
        depth = initialDepth
        seed = CGFloat(ledge.id % 97) * 0.36
        node.position = CGPoint(x: ledge.frame.minX, y: ledge.frame.maxY - 1)
        node.zPosition = ledge.isDock ? 3 : 1
        crest.fillColor = NSColor(calibratedRed: 0.93, green: 0.97, blue: 1, alpha: 0.98)
        underside.fillColor = NSColor(calibratedRed: 0.64, green: 0.78, blue: 0.91, alpha: 0.96)
        highlight.strokeColor = .white.withAlphaComponent(0.78)
        highlight.lineWidth = 0.7
        crest.strokeColor = .clear
        underside.strokeColor = .clear
        underside.zPosition = -1
        highlight.zPosition = 1
        props.zPosition = 2
        node.addChild(underside)
        node.addChild(crest)
        node.addChild(highlight)
        node.addChild(props)
        redraw()
    }

    func grow(by amount: CGFloat, limit: CGFloat) {
        depth = min(limit, depth + amount)
        redrawIfNeeded()
    }

    func deposit(_ amount: CGFloat, at x: CGFloat) {
        let cell = Int((x / Self.moundSpacing).rounded())
        mounds[cell] = min(16, (mounds[cell] ?? 0) + amount / (Self.moundSpacing * 1.3))
        needsRedraw = true
    }

    func redrawIfNeeded() {
        if needsRedraw || depth - drawnDepth > 0.2 { redraw() }
    }

    func releaseSnow() -> [(x: CGFloat, depth: CGFloat, amount: CGFloat)] {
        guard depth >= 1.6 || !mounds.isEmpty else { return [] }
        let effectiveSpans = spans.compactMap { span -> ClosedRange<CGFloat>? in
            let start = max(span.lowerBound, clearedThrough ?? span.lowerBound)
            return start < span.upperBound ? start...span.upperBound : nil
        }
        let totalWidth = effectiveSpans.reduce(CGFloat.zero) { $0 + $1.upperBound - $1.lowerBound }
        let spacing = max(16, totalWidth / 64)
        var releases: [(x: CGFloat, depth: CGFloat, amount: CGFloat)] = []
        for span in effectiveSpans {
            let width = span.upperBound - span.lowerBound
            let count = max(1, Int(ceil(width / spacing)))
            let interval = width / CGFloat(count)
            for index in 0..<count {
                let x = span.lowerBound + (CGFloat(index) + 0.5) * interval
                let height = snowHeight(at: x)
                if height > 0.34 { releases.append((x, height, height * interval)) }
            }
        }
        clearSnow()
        return releases
    }

    func clearSnow() {
        depth = 0
        mounds.removeAll()
        redraw()
    }

    private func snowHeight(at x: CGFloat) -> CGFloat {
        let waves = 0.77 + sin(x * 0.052 + seed) * 0.17 + sin(x * 0.123 - seed) * 0.075
                    + cos(x * 0.24 + seed) * 0.035
        guard !mounds.isEmpty else { return depth * waves }
        let cell = Int((x / Self.moundSpacing).rounded())
        var mound: CGFloat = 0
        for neighbor in (cell - 1)...(cell + 1) {
            let distance = abs(x - CGFloat(neighbor) * Self.moundSpacing)
            let blend = max(0, 1 - distance / (Self.moundSpacing * 1.38))
            mound += (mounds[neighbor] ?? 0) * blend * blend * (3 - 2 * blend)
        }
        return min(30, depth * waves + mound)
    }

    func redraw() {
        drawnDepth = depth
        needsRedraw = false
        let front = CGMutablePath()
        let shadow = CGMutablePath()
        let glint = CGMutablePath()

        if depth > 0.2 || !mounds.isEmpty {
            for span in spans {
                let start = max(span.lowerBound, clearedThrough ?? span.lowerBound)
                let end = span.upperBound
                let width = end - start
                guard width >= 3 else { continue }

                front.move(to: CGPoint(x: start, y: 0))
                shadow.move(to: CGPoint(x: start, y: 0))
                var previousHighlight: CGPoint?
                var shadowEdge: [CGPoint] = []
                let segments = max(2, Int(ceil(width / 3)))
                for step in 0...segments {
                    let x = start + width * CGFloat(step) / CGFloat(segments)
                    let taper = min(1, (x - start) / 12, (end - x) / 12)
                    let y = snowHeight(at: x) * taper
                    let point = CGPoint(x: x, y: y)
                    front.addLine(to: point)
                    shadow.addLine(to: CGPoint(x: x, y: y * 0.62))
                    shadowEdge.append(CGPoint(x: x, y: -min(1.5, y * 0.26)))
                    if y > 0.18 {
                        if previousHighlight == nil { glint.move(to: point) }
                        else { glint.addLine(to: point) }
                        previousHighlight = point
                    } else {
                        previousHighlight = nil
                    }
                }
                front.addLine(to: CGPoint(x: end, y: 0))
                front.addQuadCurve(to: CGPoint(x: start, y: 0), control: CGPoint(x: (start + end) / 2, y: -0.5))
                front.closeSubpath()
                shadow.addLine(to: CGPoint(x: end, y: 0))
                for point in shadowEdge.reversed() { shadow.addLine(to: point) }
                shadow.closeSubpath()
            }
        }
        crest.path = front
        underside.path = shadow
        highlight.path = glint
    }

    func detectShake(shift: CGVector, time: TimeInterval) -> Bool {
        let length = hypot(shift.dx, shift.dy)
        guard length > 10 else { return false }
        let next = CGVector(dx: shift.dx / length, dy: shift.dy / length)
        if time - lastShift > 0.38 { reversals = 0 }
        else if next.dx * direction.dx + next.dy * direction.dy < -0.55 { reversals += 1 }
        direction = next
        lastShift = time
        guard reversals >= 2 else { return false }
        reversals = 0
        return true
    }

    func addDecoration(_ node: SKNode) {
        if props.children.count >= 5 { props.children.first?.removeFromParent() }
        props.children.filter { abs($0.position.x - node.position.x) < 30 }.forEach { $0.removeFromParent() }
        props.addChild(node)
    }

    func updateVisibility() {
        for prop in props.children {
            prop.isHidden = !spans.contains { $0.contains(prop.position.x - 18) && $0.contains(prop.position.x + 18) }
        }
    }
}
