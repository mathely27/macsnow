import AppKit
import SpriteKit

final class SnowScene: SKScene {
    private static let floorID = CGWindowID.max
    private let weather = SKNode()
    private let surfaces = SKNode()
    private let effects = SKNode()
    private let lights = SKNode()
    private var lightsShown = false
    private var placementCount: [DecorationKind: Int] = [:]
    private let floor = Bank(ledge: SnowLedge(
        id: 0, frame: CGRect(x: 0, y: 0, width: 1, height: 2), spans: [], isDock: false
    ), initialDepth: 3.8)
    private var fallingSnow: [FallingSnow] = []
    private var weatherFlakes: [[WeatherFlake]] = [[], [], []]
    private var targetCounts = [0, 0, 0]
    private var targetWind: CGFloat = 0.22
    private var dockTarget: CGRect?
    private var automaticGifts = false
    private var nextGiftShower: TimeInterval = 30
    private var ledges: [CGWindowID: Bank] = [:]
    private var activeLedges: [SnowLedge] = []
    private var density: CGFloat = 1
    private var wind: CGFloat = 0.22
    private var reducedMotion = false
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
        lights.zPosition = 24
        addChild(lights)
        floor.node.zPosition = 0
        floor.spans = [0...size.width]
        floor.redraw()
        surfaces.addChild(floor.node)
        layoutWeather()
    }

    required init?(coder: NSCoder) { nil }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        buildLights()
        floor.spans = [0...size.width]
        floor.redraw()
        layoutWeather()
    }

    func apply(_ settings: SnowSettings) {
        density = CGFloat(settings.intensity) * 1.8
        targetWind = CGFloat(settings.wind) * settings.direction.sign
        let shouldDropGifts = settings.automaticGifts && settings.enabled
        if automaticGifts != shouldDropGifts {
            automaticGifts = shouldDropGifts
            nextGiftShower = sceneTime + 30
            if !shouldDropGifts { effects.childNode(withName: "gift-shower")?.removeFromParent() }
        }
        let quiet = settings.quietMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if lightsShown != settings.holidayLights || reducedMotion != quiet {
            lightsShown = settings.holidayLights
            reducedMotion = quiet
            buildLights()
        }
        let changed = enabled != settings.enabled
        enabled = settings.enabled
        view?.preferredFramesPerSecond = reducedMotion ? 30 : 60
        layoutWeather()
        if changed {
            previousTime = nil
            removeAction(forKey: "visibility")
            alpha = 0
            view?.isPaused = !enabled
            if enabled {
                let fade = SKAction.fadeIn(withDuration: reducedMotion ? 0.16 : 0.42)
                fade.timingMode = .easeInEaseOut
                run(fade, withKey: "visibility")
            }
        }
        if !settings.windowSnow || !settings.dockSnow {
            setLedges(activeLedges.filter { $0.isDock ? settings.dockSnow : settings.windowSnow })
        }
    }

    private func layoutWeather() {
        guard size.width > 0, size.height > 0 else { return }
        let area = min(1.65, max(0.40, size.width * size.height / 1_450_000))
        let baseCounts: [CGFloat] = [230, 148, 38]
        for layer in weatherFlakes.indices {
            targetCounts[layer] = Int(baseCounts[layer] * area * density * (reducedMotion ? 0.42 : 1))
        }
    }

    private func addFlakes(to layer: Int, count: Int) {
        let speed: CGFloat = [52, 94, 145][layer]
        let diameter: CGFloat = [4.1, 6.6, 10.7][layer]
        let opacity: CGFloat = [0.48, 0.77, 0.57][layer]
        let texture = SnowArtwork.weatherTextures[layer]
        for _ in 0..<count {
            let scale = CGFloat.random(in: 0.60...1.26)
            let width = diameter * scale
            let shape = layer == 2 ? SnowArtwork.airborneClusters.randomElement() ?? texture : texture
            let sprite = SKSpriteNode(texture: shape, size: CGSize(
                width: width, height: width * .random(in: 0.68...1.05)
            ))
            sprite.position = CGPoint(x: .random(in: 0...size.width), y: .random(in: 0...size.height))
            sprite.zRotation = .random(in: 0...(.pi * 2))
            sprite.alpha = 0
            weather.addChild(sprite)
            weatherFlakes[layer].append(WeatherFlake(
                sprite: sprite, position: sprite.position,
                descent: speed * (0.52 + 0.48 * scale) * .random(in: 0.80...1.20),
                drag: .random(in: 0.82...1.14), phase: .random(in: 0...(.pi * 2)),
                flutterRate: .random(in: 0.7...2.1), opacity: opacity * .random(in: 0.57...1)
            ))
        }
    }

    private func advanceWeather(by delta: CGFloat) {
        guard delta > 0 else { return }
        // Ease through calm air when the wind reverses, independently of frame rate.
        wind += (targetWind - wind) * (1 - exp(-delta * 4.5))
        let motion: CGFloat = reducedMotion ? 0.52 : 1
        let verticalRate = (0.74 + 0.19 * abs(wind)) * (reducedMotion ? 0.63 : 1)
        let gust = 1 + 0.13 * sin(sceneTime * 0.83) + 0.07 * sin(sceneTime * 1.71)
        let crosswind = wind * 158 * gust * motion
        let margin: CGFloat = 14
        let right = size.width + margin
        let width = right + margin
        let height = size.height + margin * 2
        let fadeStep = delta / (reducedMotion ? 0.18 : 0.56)
        for layer in weatherFlakes.indices {
            let target = targetCounts[layer]
            let missing = target - weatherFlakes[layer].count
            if missing > 0 {
                // Spread large slider jumps across frames. Reuse any flakes still fading out.
                let budget = Int(ceil(CGFloat(target) * min(delta, 1.0 / 30) / 0.42))
                addFlakes(to: layer, count: min(missing, budget))
            }
            let depth = CGFloat(layer)
            let drift = (5 + 5 * depth) * motion
            let layerWind = crosswind * (0.74 + 0.23 * depth)
            let response = 1 - exp(-delta * (6.5 - depth * 1.4))
            let waveTime = sceneTime * 0.78 + depth * 0.45
            weatherFlakes[layer].withUnsafeMutableBufferPointer { flakes in
                for index in flakes.indices {
                    let goal: CGFloat = index < target ? 1 : 0
                    if flakes[index].visibility != goal {
                        let old = flakes[index].visibility
                        let t = goal > old ? min(1, old + fadeStep) : max(0, old - fadeStep)
                        flakes[index].visibility = t
                        flakes[index].sprite.alpha = flakes[index].opacity * t * t * (3 - 2 * t)
                    }
                    var position = flakes[index].position
                    let phase = sceneTime * flakes[index].flutterRate + flakes[index].phase
                    // Nearby flakes ride the same passing eddy but have independent flutter.
                    let eddy = sin(position.y * 0.009 + position.x * 0.004 - waveTime)
                    let flutter = sin(phase)
                    let airflow = layerWind * flakes[index].drag + drift * (flutter + eddy * 0.85)
                    flakes[index].lateralSpeed += (airflow - flakes[index].lateralSpeed) * response
                    position.x += flakes[index].lateralSpeed * delta
                    position.y -= flakes[index].descent * verticalRate * (1 + 0.12 * cos(phase) - 0.09 * eddy) * delta
                    if layer == 2 && !reducedMotion {
                        flakes[index].sprite.zRotation = flakes[index].phase + 0.85 * flutter + 0.36 * eddy
                    }
                    if position.y < -margin {
                        position.y += height
                        position.x = .random(in: -margin...right)
                    } else if position.x < -margin {
                        position.x += width
                    } else if position.x > right {
                        position.x -= width
                    }
                    flakes[index].position = position
                    flakes[index].sprite.position = position
                }
            }
            while weatherFlakes[layer].count > target, weatherFlakes[layer].last?.visibility == 0 {
                weatherFlakes[layer].removeLast().sprite.removeFromParent()
            }
        }
    }

    private func buildLights() {
        lights.removeAllChildren()
        guard lightsShown, size.width > 2 else { return }
        lights.addChild(SnowArtwork.lightStrand(width: size.width, height: size.height,
                                              animated: !reducedMotion))
    }

    override func update(_ currentTime: TimeInterval) {
        guard enabled else { return }
        // Discard sleep gaps and limit the visible jump after a late frame.
        let elapsedFrame = currentTime - (previousTime ?? currentTime)
        previousTime = currentTime
        guard elapsedFrame > 0, elapsedFrame < 0.25 else { return }
        let delta = min(elapsedFrame, 1.0 / 24)
        sceneTime += delta
        advanceWeather(by: delta)
        advanceFallingSnow(by: delta)
        if automaticGifts && sceneTime >= nextGiftShower {
            nextGiftShower = sceneTime + 30
            showerGifts()
        }

        guard sceneTime - lastRedraw >= 0.08 else { return }
        let elapsed = min(sceneTime - lastRedraw, 0.12)
        lastRedraw = sceneTime
        for ledge in activeLedges {
            guard let bank = ledges[ledge.id] else { continue }
            let target = ledge.isDock ? 20.0 : 14.0
            let growth = elapsed * density * (ledge.isDock ? 0.45 : 0.34)
            bank.grow(by: growth, limit: target, at: sceneTime)
        }
        floor.grow(by: elapsed * density * 0.14, limit: 12, at: sceneTime)
        for decoration in effects.children.compactMap({ $0 as? WinterDecoration }) {
            decoration.position.y = floor.node.position.y + floor.placementHeight(at: decoration.position.x)
        }
    }

    func setLedges(_ snapshots: [SnowLedge]) {
        if activeLedges == snapshots {
            // Hidden banks still need to expire while the desktop is stationary.
            if ledges.count > snapshots.count { removeExpiredBanks() }
            return
        }
        let visibleIDs = Set(snapshots.map(\.id))
        for (id, bank) in ledges where !visibleIDs.contains(id) {
            if !bank.node.isHidden {
                bank.node.isHidden = true
                bank.hiddenSince = sceneTime
            }
        }
        removeExpiredBanks()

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
            bank.node.position = nextPosition
            if bank.spans != snapshot.spans {
                bank.spans = snapshot.spans
                bank.redraw()
                bank.updateVisibility()
            }
            bank.hiddenSince = nil
            bank.node.isHidden = false
        }
    }

    private func removeExpiredBanks() {
        for (id, bank) in ledges {
            guard let since = bank.hiddenSince, sceneTime - since > 90 else { continue }
            bank.node.removeFromParent()
            ledges.removeValue(forKey: id)
        }
    }

    func shakeWindow(_ id: CGWindowID, kick: CGFloat) {
        guard enabled, let bank = ledges[id], !bank.node.isHidden else { return }
        dislodge(bank, id: id, kick: kick)
    }

    func perform(_ action: SnowAction) {
        switch action {
        case .snowman:
            place(.snowman, artwork: SnowArtwork.snowman(reducedMotion: reducedMotion), fraction: 0.57)
        case .snowball:
            addSnowball()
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
        let width = decoration.hitBounds.width + 16
        let count = placementCount[kind, default: 0]
        placementCount[kind] = count + 1
        let available = activeLedges.filter {
            $0.frame.maxY + decoration.hitBounds.height + 14 < size.height
                && $0.spans.contains { $0.upperBound - $0.lowerBound >= width }
        }
        let windows = available.filter { !$0.isDock }
        let dock = available.first(where: \.isDock)
        let window = windows.randomElement()
        // Randomly choose a window ledge or the Dock whenever both are available.
        // This keeps repeated snowman/tree actions visually varied.
        let preferred = Bool.random() ? (window ?? dock) : (dock ?? window)
        if let ledge = preferred, let bank = ledges[ledge.id],
           let span = ledge.spans.max(by: { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }) {
            let halfWidth = decoration.hitBounds.width / 2
            let preferredX = span.lowerBound + (span.upperBound - span.lowerBound) * fraction
            let x = min(span.upperBound - halfWidth, max(span.lowerBound + halfWidth, preferredX))
            decoration.position = CGPoint(x: x, y: bank.placementHeight(at: x))
            bank.addDecoration(decoration)
        } else {
            let x = size.width * (0.15 + 0.70 * fraction)
            decoration.position = CGPoint(x: x, y: floor.node.position.y + floor.placementHeight(at: x))
            if effects.children.filter({ $0 is WinterDecoration }).count >= 8 {
                effects.children.first(where: { $0 is WinterDecoration })?.removeFromParent()
            }
            effects.addChild(decoration)
        }
    }

    private var snowballs: [SnowballPile] {
        effects.children.compactMap { $0 as? SnowballPile }
            + activeLedges.flatMap { ledges[$0.id]?.snowballs ?? [] }
    }

    private func addSnowball() {
        let current = snowballs
        if current.count >= 12 { current.first?.removeFromParent() }
        let ball = SnowballPile(count: 1)
        let fraction = 0.19 + CGFloat(current.count % 5) * 0.14
        placeSnowball(ball, at: CGPoint(x: size.width * fraction, y: size.height * 0.58))
        if !reducedMotion {
            ball.setScale(0.86)
            let settle = SKAction.scale(to: 1, duration: 0.25)
            settle.timingMode = .easeOut
            ball.run(settle)
        }
    }

    func snowball(at point: CGPoint) -> SnowballTarget? {
        for pile in snowballs.reversed() {
            guard let origin = visibleOrigin(of: pile) else { continue }
            let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
            if pile.containsSnow(at: local) { return SnowballTarget(pile: pile, origin: origin) }
        }
        return nil
    }

    // Test the entire sampled path, in scene coordinates, against the rendered spheres.
    func breakSnowballs(from start: CGPoint, to end: CGPoint, elapsed: TimeInterval) -> Bool {
        guard enabled else { return false }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        let transfer = min(0.065 / max(0.01, CGFloat(elapsed)), 128 / max(1, sqrt(lengthSquared)))
        var touched = false
        for pile in snowballs {
            guard visibleOrigin(of: pile) != nil else { continue }
            for ball in pile.balls.reversed() {
                let center = ball.convert(.zero, to: self)
                let radius = ball.size.width * pile.xScale * 0.49
                let projection = (center.x - start.x) * dx + (center.y - start.y) * dy
                let t = lengthSquared > 0 ? min(1, max(0, projection / lengthSquared)) : 0
                let offset = CGVector(dx: center.x - start.x - t * dx, dy: center.y - start.y - t * dy)
                guard offset.dx * offset.dx + offset.dy * offset.dy <= radius * radius else { continue }
                pile.removeBall(ball, animated: !reducedMotion)
                let impulse = CGVector(dx: dx * transfer + offset.dx * 1.6,
                                       dy: dy * transfer + offset.dy * 1.6)
                crumble(at: center, radius: radius, impulse: impulse)
                touched = true
                break
            }
        }
        return touched
    }

    private func crumble(at center: CGPoint, radius: CGFloat, impulse: CGVector) {
        let count = Int(radius * 1.45)
        let surfaces = collisionSurfaces()
        if !reducedMotion {
            snowDust(at: center, width: radius * 1.4, scale: 0.12, kick: impulse.dx * 0.25)
        }
        // Distribute fragments through the ball, with smaller grains flying farther.
        for _ in 0..<count {
            let angle = CGFloat.random(in: 0...(.pi * 2))
            let distance = radius * sqrt(CGFloat.random(in: 0...1)) * 0.88
            let x = cos(angle), y = sin(angle)
            let point = CGPoint(x: center.x + distance * x, y: center.y + distance * y)
            let diameter = CGFloat.random(in: 4...13)
            let amount = diameter * diameter * 0.50
            if reducedMotion || fallingSnow.count >= 240 {
                let hit = SnowLandingSurface.hit(from: point, to: CGPoint(x: point.x, y: 0),
                                                 below: center.y, excluding: nil, surfaces: surfaces)
                deposit(amount, hit: hit, x: point.x)
                continue
            }
            let speed = CGFloat.random(in: 75...160) * sqrt(9 / diameter)
            let velocity = CGVector(dx: x * speed + impulse.dx, dy: y * speed + impulse.dy + 35)
            launchSnow(at: point, diameter: diameter, amount: amount, velocity: velocity,
                       source: nil, sourceY: center.y)
        }
    }

    func moveSnowball(_ pile: SnowballPile, to point: CGPoint) {
        if pile.parent !== effects {
            pile.removeFromParent()
            effects.addChild(pile)
        }
        pile.position = CGPoint(x: min(size.width - 22, max(22, point.x)),
                                y: min(size.height - 25, max(2, point.y)))
        pile.zPosition = 3
    }

    func dropSnowball(_ pile: SnowballPile) {
        let point = pile.position
        let matches = snowballs.compactMap { other -> (pile: SnowballPile, origin: CGPoint, score: CGFloat)? in
            guard other !== pile, pile.count + other.count <= 3,
                  let origin = visibleOrigin(of: other) else { return nil }
            let horizontal = abs(point.x - origin.x)
            let landingHeight = origin.y + other.height - 17
            let vertical = abs(point.y - landingHeight)
            let overlaps = point.y + pile.height >= origin.y + 11 && point.y <= landingHeight + 33
            guard horizontal < 42, overlaps else { return nil }
            return (other, origin, horizontal + vertical * 0.65)
        }
        guard let match = matches.min(by: { $0.score < $1.score }) else {
            placeSnowball(pile, at: point)
            return
        }
        let (other, origin, _) = match
        let count = pile.count + other.count
        let parent = other.parent
        let rest = other.position
        pile.removeFromParent()
        other.removeFromParent()
        if count >= 3 {
            let snowman = WinterDecoration(kind: .snowman, artwork: SnowArtwork.snowman(
                reducedMotion: reducedMotion, build: false
            ))
            snowman.position = rest
            (parent ?? effects).addChild(snowman)
        } else {
            let stack = SnowballPile(count: count)
            stack.position = origin
            placeSnowball(stack, at: origin)
        }
    }

    private func placeSnowball(_ pile: SnowballPile, at point: CGPoint) {
        pile.removeFromParent()
        pile.zPosition = 0
        let landing = activeLedges.compactMap { ledge -> Bank? in
            guard let bank = ledges[ledge.id], bank.node.position.y <= point.y + 13,
                  bank.spans.contains(where: { $0.contains(point.x - bank.node.position.x) }) else { return nil }
            return bank
        }.max { $0.node.position.y < $1.node.position.y }
        if let landing {
            let x = point.x - landing.node.position.x
            pile.position = CGPoint(x: x, y: landing.placementHeight(at: x))
            landing.addSnowball(pile)
        } else {
            pile.position = CGPoint(x: point.x, y: floor.node.position.y + floor.placementHeight(at: point.x))
            effects.addChild(pile)
        }
    }

    private func visibleOrigin(of sprite: SKNode) -> CGPoint? {
        guard enabled else { return nil }
        var ancestor: SKNode? = sprite
        while let node = ancestor {
            if node.isHidden { return nil }
            if node === self { return sprite.convert(.zero, to: self) }
            ancestor = node.parent
        }
        return nil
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
        guard !decoration.isRemoving, let origin = visibleOrigin(of: decoration) else { return nil }
        return DecorationTarget(decoration: decoration,
                                bounds: decoration.hitBounds.offsetBy(dx: origin.x, dy: origin.y))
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
            return SnowLandingSurface(id: ledge.id, origin: bank.node.position, spans: bank.spans,
                                      crest: bank.crestHeight)
        } + [SnowLandingSurface(id: Self.floorID, origin: floor.node.position,
                                spans: floor.spans, crest: floor.crestHeight)]
    }

    private func dislodge(_ bank: Bank, id: CGWindowID, kick: CGFloat = 0) {
        let releases = bank.releaseSnow(at: sceneTime)
        guard !releases.isEmpty else { return }
        let collisionSurfaces = collisionSurfaces()
        let origin = bank.node.position
        for release in releases {
            let start = CGPoint(x: origin.x + release.x, y: origin.y + release.depth * CGFloat.random(in: 0.15...1))
            if reducedMotion || fallingSnow.count >= 240 {
                let ground = CGPoint(x: start.x, y: floor.node.position.y)
                let landing = SnowLandingSurface.hit(from: start, to: ground, below: origin.y,
                                                     excluding: id, surfaces: collisionSurfaces)
                deposit(release.amount, hit: landing, x: start.x)
                continue
            }

            let diameter = min(17, max(3.5, sqrt(release.amount) * CGFloat.random(in: 0.65...1.35)))
            let velocity = CGVector(dx: kick * CGFloat.random(in: 0.4...1.5) + CGFloat.random(in: -58...58),
                                    dy: CGFloat.random(in: -235 ... -32))
            launchSnow(at: start, diameter: diameter, amount: release.amount, velocity: velocity,
                       source: id, sourceY: origin.y)
        }
    }

    private func launchSnow(at point: CGPoint, diameter: CGFloat, amount: CGFloat,
                            velocity: CGVector, source: CGWindowID?, sourceY: CGFloat) {
        let node = SKSpriteNode(texture: SnowArtwork.looseSnow)
        node.size = CGSize(width: diameter, height: diameter * CGFloat.random(in: 0.64...1.04))
        // A few attached grains give larger pieces a broken edge as they tumble.
        if source == nil, diameter > 10 {
            for side: CGFloat in [-1, 1] {
                let grain = SKSpriteNode(texture: SnowArtwork.looseSnow)
                let width = diameter * CGFloat.random(in: 0.36...0.64)
                grain.size = CGSize(width: width, height: width * 0.84)
                grain.position = CGPoint(x: side * diameter * 0.31, y: diameter * .random(in: -0.21...0.21))
                node.addChild(grain)
            }
        }
        node.position = point
        node.alpha = CGFloat.random(in: 0.78...1)
        node.zRotation = CGFloat.random(in: -.pi ... .pi)
        effects.addChild(node)
        fallingSnow.append(FallingSnow(
            node: node, source: source, sourceY: sourceY, amount: amount, velocity: velocity,
            terminalSpeed: 200 + diameter * 22, spin: CGFloat.random(in: -5...5)
        ))
    }

    private func advanceFallingSnow(by delta: CGFloat) {
        guard !fallingSnow.isEmpty, delta > 0 else { return }
        let collisionSurfaces = collisionSurfaces()
        let drag = exp(-delta * 1.1)
        let right = size.width - 2
        let floorY = floor.node.position.y
        var survivors = 0
        for index in fallingSnow.indices {
            var parcel = fallingSnow[index]
            let previous = parcel.node.position
            parcel.velocity.dx = parcel.velocity.dx * drag + wind * delta * 17
            // Powder catches the air sooner than heavy clumps.
            let previousDY = parcel.velocity.dy
            let ratio = previousDY / parcel.terminalSpeed
            parcel.velocity.dy -= 760 * (1 + ratio * abs(ratio)) * delta
            let next = CGPoint(
                x: min(right, max(2, previous.x + parcel.velocity.dx * delta)),
                y: previous.y + (previousDY + parcel.velocity.dy) * 0.5 * delta
            )
            let hit = SnowLandingSurface.hit(from: previous, to: next, below: parcel.sourceY,
                                             excluding: parcel.source, surfaces: collisionSurfaces)
            if hit != nil || next.y <= floorY {
                deposit(parcel.amount, hit: hit, x: next.x)
                if parcel.amount > 57, let hit, effects.children.count < 80, !reducedMotion {
                    snowDust(at: hit.point, width: 5, scale: 0.09, kick: parcel.velocity.dx * 0.2)
                }
                if let hit, !reducedMotion {
                    parcel.node.position = hit.point
                    parcel.node.run(.sequence([
                        .group([.scaleY(to: 0.22, duration: 0.11), .fadeOut(withDuration: 0.11)]),
                        .removeFromParent()
                    ]))
                } else {
                    parcel.node.removeFromParent()
                }
            } else {
                parcel.node.position = next
                parcel.node.zRotation += parcel.spin * delta
                fallingSnow[survivors] = parcel
                survivors += 1
            }
        }
        fallingSnow.removeLast(fallingSnow.count - survivors)
    }

    private func deposit(_ amount: CGFloat, hit: SnowLandingSurface.Hit?, x: CGFloat) {
        if let hit {
            let bank = hit.id == Self.floorID ? floor : ledges[hit.id]
            bank?.deposit(amount, at: hit.localX)
        } else {
            floor.deposit(amount, at: x)
        }
    }

    private func snowDust(at point: CGPoint, width: CGFloat, scale: CGFloat, kick: CGFloat) {
        let dust = SKEmitterNode()
        dust.position = point
        dust.particleTexture = SnowArtwork.looseSnow
        dust.numParticlesToEmit = width > 20 ? min(70, Int(width / 8) + 10) : 5
        dust.particleBirthRate = 520
        dust.particlePositionRange = CGVector(dx: width, dy: 2)
        dust.particleLifetime = 0.32
        dust.particleLifetimeRange = 0.24
        dust.particleSpeed = 31
        dust.particleSpeedRange = 34
        dust.emissionAngle = .pi / 2 - kick * 0.025
        dust.emissionAngleRange = .pi * 0.87
        dust.yAcceleration = -115
        dust.particleScale = scale
        dust.particleScaleRange = scale * 1.2
        dust.particleAlpha = 0.68
        dust.particleAlphaSpeed = -1.8
        effects.addChild(dust)
        dust.run(.sequence([.wait(forDuration: 0.65), .removeFromParent()]))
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
        truck.position = CGPoint(x: target.minX - 77, y: y)
        truck.setScale(1.27)
        effects.addChild(truck)

        let distance = target.width + 155
        let duration = TimeInterval(min(8, max(2.2, distance / 145)))
        let drive = SKAction.customAction(withDuration: duration) { [weak self] node, time in
            let progress = min(1, CGFloat(time) / duration)
            node.position = CGPoint(x: target.minX - 77 + distance * progress, y: y + sin(progress * 59) * 0.55)
            guard let bank = self?.ledges[0] else { return }
            bank.clearedThrough = node.position.x + 49 - bank.node.position.x
            bank.redraw()
        }
        truck.run(.sequence([drive, .fadeOut(withDuration: 0.24), .run { [weak self] in
            guard let bank = self?.ledges[0] else { return }
            bank.clearedThrough = nil
            bank.clearSnow()
        }, .removeFromParent()]))
    }

    func hideDock() {
        if activeLedges.contains(where: \.isDock) {
            setLedges(activeLedges.filter { !$0.isDock })
        }
        setDockTarget(nil)
    }

    func setDockTarget(_ frame: CGRect?) {
        if frame == nil, dockTarget != nil {
            effects.childNode(withName: "gift-shower")?.removeFromParent()
            effects.childNode(withName: "plow")?.removeFromParent()
            if let bank = ledges[0], bank.clearedThrough != nil {
                bank.clearedThrough = nil
                bank.redraw()
            }
        }
        dockTarget = frame
    }

    private func showerGifts() {
        guard let dock = dockTarget, dock.width > 50 else { return }
        effects.childNode(withName: "gift-shower")?.removeFromParent()
        let shower = SKNode()
        shower.name = "gift-shower"
        effects.addChild(shower)
        let count = Int.random(in: 4...5)
        for index in 0..<count {
            let fraction = CGFloat(index + 1) / CGFloat(count + 1)
            let x = dock.minX + dock.width * fraction
            let target = CGPoint(x: x, y: dock.maxY + 3)
            let gift = SnowArtwork.gift()
            gift.setScale(CGFloat.random(in: 1.00...1.32))
            gift.position = reducedMotion ? target : CGPoint(x: x + .random(in: -32...32), y: size.height - 4)
            gift.alpha = 0
            shower.addChild(gift)
            let duration = reducedMotion ? 0.22 : Double.random(in: 1.35...1.85)
            let fall = SKAction.move(to: target, duration: duration)
            fall.timingMode = .easeIn
            let spin = SKAction.rotate(toAngle: reducedMotion ? 0 : .random(in: -0.32...0.32), duration: duration)
            let settle = SKAction.rotate(toAngle: 0, duration: 0.20)
            settle.timingMode = .easeOut
            gift.run(.sequence([
                .wait(forDuration: Double(index) * 0.18),
                .group([fall, spin, .fadeIn(withDuration: 0.25)]), settle,
                .wait(forDuration: 12), .fadeOut(withDuration: 0.5), .removeFromParent()
            ]))
        }
        shower.run(.sequence([.wait(forDuration: 17), .removeFromParent()]))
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
        car.setScale(1.64)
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
        let dock = dockTarget ?? activeLedges.first(where: \.isDock)?.frame
        let target = CGPoint(x: dock?.midX ?? size.width * 0.57, y: (dock?.maxY ?? 12) + 3)
        let release = CGPoint(x: target.x, y: size.height * 0.74)
        if reducedMotion {
            dropGift(from: target, to: target)
            return
        }

        let sleigh = SnowArtwork.sleigh()
        sleigh.setScale(1.66)
        sleigh.name = "sleigh"
        sleigh.position = CGPoint(x: size.width + 265, y: size.height * 0.79)
        effects.addChild(sleigh)
        let enter = SKAction.move(to: release, duration: max(1.3, (size.width - target.x) / 300))
        let leave = SKAction.move(to: CGPoint(x: -305, y: size.height * 0.82),
                                  duration: max(1.5, target.x / 265))
        sleigh.run(.sequence([enter, .run { [weak self] in self?.dropGift(from: release, to: target) },
                              leave, .removeFromParent()]))
    }

    private func dropGift(from start: CGPoint, to target: CGPoint) {
        effects.childNode(withName: "gift")?.removeFromParent()
        let gift = SnowArtwork.gift()
        gift.setScale(1.23)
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

enum DecorationKind: Hashable {
    case snowman, tree

    var bounds: CGRect {
        switch self {
        case .snowman: CGRect(x: -43, y: 0, width: 86, height: 134)
        case .tree: CGRect(x: -48, y: 0, width: 96, height: 158)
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
    let hitBounds: CGRect
    var isRemoving = false

    init(kind: DecorationKind, artwork: SKNode) {
        self.kind = kind
        if let sprite = artwork.children.first as? SKSpriteNode {
            hitBounds = CGRect(x: -sprite.size.width / 2, y: 0, width: sprite.size.width, height: sprite.size.height)
        } else {
            hitBounds = kind.bounds
        }
        super.init()
        addChild(artwork)
    }

    required init?(coder: NSCoder) { nil }
}

struct DecorationTarget {
    let decoration: WinterDecoration
    let bounds: CGRect
}

final class SnowballPile: SKNode {
    private(set) var balls: [SKSpriteNode]
    var count: Int { balls.count }
    var height: CGFloat { balls.map { $0.frame.maxY }.max() ?? 0 }

    init(count: Int) {
        let artwork = SnowArtwork.stackedSnowballs(count)
        balls = artwork.children.compactMap { $0 as? SKSpriteNode }
        super.init()
        addChild(artwork)
    }

    required init?(coder: NSCoder) { nil }

    func containsSnow(at point: CGPoint) -> Bool {
        balls.contains { ball in
            hypot(point.x - ball.position.x, point.y - ball.position.y) <= ball.size.width / 2
        }
    }

    func removeBall(_ ball: SKSpriteNode, animated: Bool) {
        ball.removeFromParent()
        balls.removeAll { $0 === ball }
        guard let remaining = balls.first else {
            removeFromParent()
            return
        }
        // A top ball loses its support when the base crumbles.
        let rest = remaining.size.height / 2
        guard remaining.position.y > rest else { return }
        let drop = SKAction.move(to: CGPoint(x: 0, y: rest), duration: animated ? 0.32 : 0)
        drop.timingMode = .easeIn
        remaining.run(drop)
    }
}

struct SnowballTarget {
    let pile: SnowballPile
    let origin: CGPoint
}

private struct WeatherFlake {
    let sprite: SKSpriteNode
    var position: CGPoint
    let descent: CGFloat
    let drag: CGFloat
    let phase: CGFloat
    let flutterRate: CGFloat
    let opacity: CGFloat
    var lateralSpeed: CGFloat = 0
    var visibility: CGFloat = 0
}

private struct FallingSnow {
    let node: SKSpriteNode
    let source: CGWindowID?
    let sourceY: CGFloat
    let amount: CGFloat
    var velocity: CGVector
    let terminalSpeed: CGFloat
    let spin: CGFloat
}

struct SnowLandingSurface {
    struct Hit {
        let id: CGWindowID
        let localX: CGFloat
        let point: CGPoint
    }

    let id: CGWindowID
    let origin: CGPoint
    let spans: [ClosedRange<CGFloat>]
    var crest: (CGFloat) -> CGFloat = { _ in 0 }

    static func hit(from previous: CGPoint, to next: CGPoint, below sourceY: CGFloat,
                    excluding source: CGWindowID?, surfaces: [SnowLandingSurface]) -> Hit? {
        guard next.y < previous.y else { return nil }
        var top = -CGFloat.infinity
        var hit: Hit?
        for surface in surfaces where surface.id != source && surface.origin.y < sourceY - 0.5 {
            guard surface.origin.y + 32 >= next.y, surface.origin.y <= previous.y else { continue }
            let localStart = previous.x - surface.origin.x
            let localEnd = next.x - surface.origin.x
            let startHeight = surface.origin.y + surface.crest(localStart)
            let endHeight = surface.origin.y + surface.crest(localEnd)
            let above = previous.y - startHeight
            let below = next.y - endHeight
            let progress: CGFloat
            if above < 0, previous.y >= surface.origin.y - 0.5 {
                // Other flakes may have raised the crest since the preceding frame.
                progress = 0
            } else if above >= 0, below <= 0, above > below {
                progress = above / (above - below)
            } else {
                continue
            }
            let localX = localStart + progress * (localEnd - localStart)
            let y = progress == 0 ? startHeight : previous.y + progress * (next.y - previous.y)
            guard y > top, surface.spans.contains(where: { $0.contains(localX) }) else { continue }
            top = y
            hit = Hit(id: surface.id, localX: localX, point: CGPoint(x: surface.origin.x + localX, y: y))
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
    private var resumeGrowthAt: TimeInterval = 0
    private var mounds: [Int: CGFloat] = [:]
    private var needsRedraw = false
    var decorations: [WinterDecoration] {
        props.children.reversed().compactMap { $0 as? WinterDecoration }
    }
    var snowballs: [SnowballPile] { props.children.compactMap { $0 as? SnowballPile } }
    var hiddenSince: TimeInterval?
    var clearedThrough: CGFloat?

    init(ledge: SnowLedge, initialDepth: CGFloat = 4.6) {
        spans = ledge.spans
        depth = initialDepth
        seed = CGFloat(ledge.id % 97) * 0.36
        node.position = CGPoint(x: ledge.frame.minX, y: ledge.frame.maxY - 1)
        node.zPosition = ledge.isDock ? 3 : 1
        crest.fillColor = NSColor(calibratedRed: 0.89, green: 0.95, blue: 0.99, alpha: 0.98)
        underside.fillColor = NSColor(calibratedRed: 0.57, green: 0.72, blue: 0.87, alpha: 0.56)
        highlight.strokeColor = .white.withAlphaComponent(0.67)
        highlight.lineWidth = 0.85
        crest.strokeColor = .clear
        underside.strokeColor = .clear
        underside.zPosition = 0.25
        highlight.zPosition = 1
        props.zPosition = 2
        node.addChild(underside)
        node.addChild(crest)
        node.addChild(highlight)
        node.addChild(props)
        redraw()
    }

    func grow(by amount: CGFloat, limit: CGFloat, at time: TimeInterval) {
        if time >= resumeGrowthAt { depth = min(limit, depth + amount) }
        redrawIfNeeded()
    }

    func deposit(_ amount: CGFloat, at x: CGFloat) {
        let cell = Int((x / Self.moundSpacing).rounded())
        mounds[cell] = min(21, (mounds[cell] ?? 0) + amount / (Self.moundSpacing * 1.18))
        needsRedraw = true
    }

    func redrawIfNeeded() {
        if needsRedraw || depth - drawnDepth > 0.2 { redraw() }
    }

    func releaseSnow(at time: TimeInterval) -> [(x: CGFloat, depth: CGFloat, amount: CGFloat)] {
        // Repeated flicks should also clear a thin, newly formed crust.
        resumeGrowthAt = time + 1.2
        guard depth > 0 || !mounds.isEmpty else { return [] }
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
                let x = span.lowerBound + (CGFloat(index) + .random(in: 0.08...0.92)) * interval
                let height = crestHeight(at: x)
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

    func crestHeight(at x: CGFloat) -> CGFloat {
        guard let span = spans.first(where: { $0.contains(x) && x >= (clearedThrough ?? $0.lowerBound) }) else { return 0 }
        let start = max(span.lowerBound, clearedThrough ?? span.lowerBound)
        return snowHeight(at: x) * min(1, (x - start) / 12, (span.upperBound - x) / 12)
    }

    func placementHeight(at x: CGFloat) -> CGFloat {
        max(1, crestHeight(at: x) - 1)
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
                    shadow.addLine(to: CGPoint(x: x, y: y * (0.30 + sin(x * 0.044 + seed) * 0.10)))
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
        for prop in props.children { prop.position.y = placementHeight(at: prop.position.x) }
    }

    func addDecoration(_ node: SKNode) {
        if decorations.count >= 5 { decorations.last?.removeFromParent() }
        decorations.filter { abs($0.position.x - node.position.x) < 30 }.forEach { $0.removeFromParent() }
        props.addChild(node)
    }

    func addSnowball(_ pile: SnowballPile) {
        props.addChild(pile)
    }

    func updateVisibility() {
        for prop in props.children {
            prop.isHidden = !spans.contains { $0.contains(prop.position.x - 18) && $0.contains(prop.position.x + 18) }
        }
    }
}
