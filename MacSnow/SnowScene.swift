import AppKit
import SpriteKit

final class SnowScene: SKScene {
    private let weather = SKNode()
    private let surfaces = SKNode()
    private let effects = SKNode()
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
        makeWeather()
    }

    required init?(coder: NSCoder) { nil }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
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
            emitter.particleTexture = SnowArtwork.flake
            emitter.particleBlendMode = .alpha
            emitter.particleColorBlendFactor = 0
            emitter.particleLifetimeRange = 2
            emitter.particlePositionRange = CGVector(dx: 0, dy: 55)
            emitter.emissionAngle = -.pi / 2
            emitter.emissionAngleRange = 0.30
            emitter.particleSpeed = [42, 68, 102][layer]
            emitter.particleSpeedRange = [18, 26, 39][layer]
            emitter.particleRotationRange = .pi * 2
            emitter.particleRotationSpeed = [-0.7, 1.15, -0.83][layer]
            emitter.particleScale = [0.085, 0.15, 0.25][layer]
            emitter.particleScaleRange = [0.075, 0.13, 0.24][layer]
            emitter.particleAlphaSequence = SKKeyframeSequence(
                keyframeValues: [0, [0.39, 0.72, 0.82][layer], [0.28, 0.67, 0.74][layer], 0],
                times: [0, 0.05, 0.87, 1]
            )
            weather.addChild(emitter)
            emitters.append(emitter)
        }
        layoutWeather()
        for emitter in emitters { emitter.advanceSimulationTime(6) }
    }

    private func layoutWeather() {
        let area = min(1.9, max(0.48, size.width * size.height / 1_450_000))
        for (layer, emitter) in emitters.enumerated() {
            emitter.position = CGPoint(x: size.width / 2 - 55, y: size.height + 20)
            emitter.particlePositionRange.dx = size.width + 340
            emitter.particleLifetime = min(36, max(10, size.height / emitter.particleSpeed + 5))
            emitter.particleBirthRate = [19, 13, 6][layer] * area * density * (reducedMotion ? 0.33 : 1)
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

        guard sceneTime - lastRedraw >= 0.08 else { return }
        let elapsed = min(sceneTime - lastRedraw, 0.12)
        lastRedraw = sceneTime
        for ledge in activeLedges {
            guard let bank = ledges[ledge.id] else { continue }
            let target = ledge.isDock ? 19.0 : 12.0
            let nextDepth = min(target, bank.depth + elapsed * density * (ledge.isDock ? 0.36 : 0.25))
            if nextDepth - bank.drawnDepth > 0.20 || bank.depth == 0 {
                bank.depth = nextDepth
                bank.redraw()
            } else {
                bank.depth = nextDepth
            }
        }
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
                if shakeWindows && !snapshot.isDock && !bank.node.isHidden && bank.detectShake(
                    shift: nextPosition.x - bank.node.position.x, time: sceneTime
                ) {
                    dislodge(bank)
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
    }

    func perform(_ action: SnowAction) {
        switch action {
        case .snowman:
            place(SnowArtwork.snowman(reducedMotion: reducedMotion), width: 82, fraction: 0.57)
        case .tree:
            place(SnowArtwork.tree(reducedMotion: reducedMotion), width: 80, fraction: 0.29)
        case .gondola:
            gondola()
        case .delivery:
            deliver()
        case .plow:
            plow()
        case .shake:
            for ledge in activeLedges {
                if let bank = ledges[ledge.id] { dislodge(bank) }
            }
        }
    }

    private func place(_ decoration: SKNode, width: CGFloat, fraction: CGFloat) {
        if let ledge = activeLedges.first(where: { $0.spans.contains { $0.upperBound - $0.lowerBound >= width } }),
           let bank = ledges[ledge.id],
           let span = ledge.spans.max(by: { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }) {
            decoration.position = CGPoint(x: span.lowerBound + (span.upperBound - span.lowerBound) * fraction, y: 3)
            bank.addDecoration(decoration)
        } else {
            decoration.position = CGPoint(x: size.width * (0.15 + 0.70 * fraction), y: 14)
            if effects.children.filter({ $0.name == "decoration" }).count >= 8 {
                effects.children.first(where: { $0.name == "decoration" })?.removeFromParent()
            }
            decoration.name = "decoration"
            effects.addChild(decoration)
        }
    }

    private func dislodge(_ bank: Bank) {
        guard bank.depth >= 1.6 else { return }
        let depth = bank.depth
        bank.depth = 0
        bank.redraw()
        guard !reducedMotion else { return }

        for span in bank.spans.prefix(4) {
            let width = span.upperBound - span.lowerBound
            let puff = SKEmitterNode()
            puff.particleTexture = SnowArtwork.flake
            puff.particleBirthRate = 430
            puff.numParticlesToEmit = Int(min(62, max(12, width / 8 + depth)))
            puff.particlePositionRange = CGVector(dx: width, dy: 3)
            puff.particleLifetime = 0.85
            puff.particleLifetimeRange = 0.4
            puff.emissionAngle = .pi / 2
            puff.emissionAngleRange = .pi
            puff.particleSpeed = 28
            puff.particleSpeedRange = 46
            puff.particleScale = 0.14
            puff.particleScaleRange = 0.19
            puff.particleAlpha = 0.81
            puff.particleAlphaSpeed = -0.73
            puff.yAcceleration = -106
            puff.position = CGPoint(x: bank.node.position.x + (span.lowerBound + span.upperBound) / 2,
                                    y: bank.node.position.y + depth / 2)
            effects.addChild(puff)
            puff.run(.sequence([.wait(forDuration: 1.7), .removeFromParent()]))
        }
    }

    private func plow() {
        guard effects.childNode(withName: "plow") == nil else { return }
        let ledge = activeLedges.first(where: \.isDock)
        let target = ledge?.frame ?? CGRect(x: size.width * 0.12, y: 0, width: size.width * 0.76, height: 10)
        guard !reducedMotion else {
            if let bank = ledges[0] { dislodge(bank) }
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
            bank.depth = 0
            bank.clearedThrough = nil
            bank.redraw()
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

private final class Bank {
    let node = SKNode()
    private let crest = SKShapeNode()
    private let underside = SKShapeNode()
    private let highlight = SKShapeNode()
    private let props = SKNode()
    private let seed: CGFloat
    var spans: [ClosedRange<CGFloat>]
    var depth: CGFloat = 1.4
    private(set) var drawnDepth: CGFloat = 0
    var lastSeen: TimeInterval = 0
    var clearedThrough: CGFloat?
    private var direction: CGFloat = 0
    private var lastShift: TimeInterval = 0
    private var reversals: Int = 0

    init(ledge: SnowLedge) {
        spans = ledge.spans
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

    func redraw() {
        drawnDepth = depth
        let front = CGMutablePath()
        let shadow = CGMutablePath()
        let glint = CGMutablePath()

        if depth > 0.2 {
            for span in spans {
                let start = max(span.lowerBound, clearedThrough ?? span.lowerBound)
                let end = span.upperBound
                let width = end - start
                guard width >= 3 else { continue }

                front.move(to: CGPoint(x: start, y: 0))
                shadow.move(to: CGPoint(x: start, y: 0))
                glint.move(to: CGPoint(x: start, y: 0))
                let segments = max(2, Int(ceil(width / 3)))
                for step in 0...segments {
                    let x = start + width * CGFloat(step) / CGFloat(segments)
                    let taper = min(1, (x - start) / 12, (end - x) / 12)
                    let waves = 0.77 + sin(x * 0.052 + seed) * 0.17 + sin(x * 0.123 - seed) * 0.075
                               + cos(x * 0.24 + seed) * 0.035
                    let y = depth * taper * waves
                    front.addLine(to: CGPoint(x: x, y: y))
                    shadow.addLine(to: CGPoint(x: x, y: y * 0.62))
                    glint.addLine(to: CGPoint(x: x, y: y))
                }
                front.addLine(to: CGPoint(x: end, y: 0))
                front.addQuadCurve(to: CGPoint(x: start, y: 0), control: CGPoint(x: (start + end) / 2, y: -0.5))
                front.closeSubpath()
                shadow.addLine(to: CGPoint(x: end, y: 0))
                shadow.addQuadCurve(to: CGPoint(x: start, y: 0), control: CGPoint(x: (start + end) / 2, y: -3.0))
                shadow.closeSubpath()
            }
        }
        crest.path = front
        underside.path = shadow
        highlight.path = glint
    }

    func detectShake(shift: CGFloat, time: TimeInterval) -> Bool {
        guard abs(shift) > 13 else { return false }
        let next: CGFloat = shift > 0 ? 1 : -1
        if time - lastShift > 0.44 { reversals = 0 }
        else if direction != 0 && next != direction { reversals += 1 }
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
