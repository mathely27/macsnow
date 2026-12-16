import AppKit
import SpriteKit

enum SnowArtwork {
    static let flake = texture(side: 40) { context, size in
        let center = CGPoint(x: size / 2, y: size / 2)
        let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor.white.withAlphaComponent(0.94).cgColor,
            NSColor(calibratedRed: 0.89, green: 0.95, blue: 1, alpha: 0.58).cgColor,
            NSColor.white.withAlphaComponent(0).cgColor
        ] as CFArray, locations: [0, 0.40, 1])!
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: 0.83, y: 1)
        context.drawRadialGradient(glow, startCenter: .zero, startRadius: 1,
                                   endCenter: .zero, endRadius: size * 0.39, options: [])
        context.restoreGState()

        context.setLineCap(.round)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.72).cgColor)
        context.setLineWidth(2.2)
        for i in 0..<6 {
            let angle = CGFloat(i) * .pi / 3 + 0.19
            let axis = CGVector(dx: cos(angle), dy: sin(angle))
            context.move(to: center)
            context.addLine(to: CGPoint(x: center.x + axis.dx * 12.7, y: center.y + axis.dy * 12.7))
            for side in [-1.0, 1.0] {
                let fork = angle + side * 0.81
                context.move(to: CGPoint(x: center.x + axis.dx * 6.4, y: center.y + axis.dy * 6.4))
                context.addLine(to: CGPoint(x: center.x + axis.dx * 6.4 + cos(fork) * 4.8,
                                            y: center.y + axis.dy * 6.4 + sin(fork) * 4.8))
            }
        }
        context.strokePath()
    }

    static let weatherTextures = [
        snowPellet(side: 9, edge: 0.32),
        snowPellet(side: 14, edge: 0.40),
        snowPellet(side: 23, edge: 0.35)
    ]
    // Soft, uneven clusters for nearby snow. Only build these textures once.
    static let airborneClusters: [SKTexture] = (0..<3).map { variant in
        texture(side: 48) { context, size in
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor.white.cgColor, color(0xeaf5ff, alpha: 0.76).cgColor,
                color(0xd9edff, alpha: 0).cgColor
            ] as CFArray, locations: [0, 0.48, 1])!
            for grain in 0..<9 {
                let angle = CGFloat(grain) * 2.4 + CGFloat(variant)
                let spread = size * 0.24 * sqrt(CGFloat(grain) / 8)
                let point = CGPoint(x: size / 2 + cos(angle) * spread,
                                    y: size / 2 + sin(angle) * spread * 0.84)
                let radius = size * (grain == 0 ? 0.28 : 0.12 + CGFloat((grain + variant) % 4) * 0.032)
                context.drawRadialGradient(gradient, startCenter: point, startRadius: 0,
                                           endCenter: point, endRadius: radius, options: [])
            }
        }
    }

    static let looseSnow = snowPellet(side: 40, edge: 0.43)

    private static func snowPellet(side: Int, edge: CGFloat) -> SKTexture {
        texture(side: side) { context, size in
            let center = CGPoint(x: size * 0.51, y: size * 0.48)
            let paleSnow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                NSColor.white.cgColor, color(0xf4fbff).cgColor, color(0xc6e0f2, alpha: 0.95).cgColor,
                color(0x9bbbd7, alpha: 0.63).cgColor, color(0x9bbbd7, alpha: 0).cgColor
            ] as CFArray, locations: [0, 0.39, 0.73, 0.88, 1])!
            context.drawRadialGradient(
                paleSnow, startCenter: CGPoint(x: size * 0.39, y: size * 0.65), startRadius: 0,
                endCenter: center, endRadius: size * edge, options: []
            )
            guard side >= 14 else { return }
            context.addEllipse(in: CGRect(x: center.x - size * edge * 0.75, y: center.y - size * edge * 0.75,
                                          width: size * edge * 1.5, height: size * edge * 1.5))
            context.clip()
            for index in 0..<side * 2 {
                let x = CGFloat((index * 61 + 9) % 103) / 103 * size
                let y = CGFloat((index * 37 + 2) % 107) / 107 * size
                let grain = CGFloat(index % 3 + 1) * size * 0.014
                context.setFillColor(index.isMultiple(of: 3) ? color(0xc0dae9, alpha: 0.32).cgColor
                                     : NSColor.white.withAlphaComponent(0.40).cgColor)
                context.fillEllipse(in: CGRect(x: x, y: y, width: grain, height: grain))
            }
        }
    }

    private static let snowmanTexture = assetTexture("Snowman")
    private static let treeTexture = assetTexture("Tree")

    private static func assetTexture(_ name: String) -> SKTexture? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "WinterArt"),
              let image = NSImage(contentsOf: url) else { return nil }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }

    private static func decorationSprite(_ texture: SKTexture, height: CGFloat, reducedMotion: Bool) -> SKNode {
        let artwork = SKNode()
        let size = texture.size()
        let sprite = SKSpriteNode(texture: texture,
                                  size: CGSize(width: size.width / size.height * height, height: height))
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
        artwork.addChild(sprite)
        artwork.alpha = 0
        let fade = SKAction.fadeIn(withDuration: reducedMotion ? 0.16 : 0.38)
        fade.timingMode = .easeOut
        if reducedMotion {
            artwork.run(fade)
        } else {
            artwork.setScale(0.91)
            let rise = SKAction.scale(to: 1, duration: 0.38)
            rise.timingMode = .easeOut
            artwork.run(.group([fade, rise]))
        }
        return artwork
    }

    private static let snowball = texture(side: 96) { context, size in
        let bounds = CGRect(x: 1, y: 1, width: size - 2, height: size - 2)
        context.addEllipse(in: bounds)
        context.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor.white.cgColor, color(0xe4f4fb).cgColor, color(0xaacbdc).cgColor, color(0x6f98b6).cgColor
        ] as CFArray, locations: [0, 0.46, 0.82, 1])!
        context.drawRadialGradient(gradient,
                                   startCenter: CGPoint(x: size * 0.35, y: size * 0.68), startRadius: 2,
                                   endCenter: CGPoint(x: size * 0.53, y: size * 0.46),
                                   endRadius: size * 0.56, options: [.drawsAfterEndLocation])
        for index in 0..<180 {
            let x = CGFloat((index * 73 + 9) % 179) / 179 * size
            let y = CGFloat((index * 43 + 3) % 181) / 181 * size
            let grain = CGFloat(index % 4 + 1) * 0.5
            context.setFillColor((index.isMultiple(of: 3) ? NSColor.white.withAlphaComponent(0.58)
                                  : color(0x84a9c3, alpha: 0.21)).cgColor)
            context.fillEllipse(in: CGRect(x: x, y: y, width: grain, height: grain * 0.85))
        }
    }

    static func snowman(reducedMotion: Bool, build: Bool = true) -> SKNode {
        if let texture = snowmanTexture {
            let artwork = decorationSprite(texture, height: 185, reducedMotion: reducedMotion)
            if reducedMotion || !build { return artwork }

            // Keep the final sprite first so the hover affordance measures its real size.
            artwork.removeAllActions()
            artwork.alpha = 1
            artwork.setScale(1)
            guard let finalSprite = artwork.children.first else { return artwork }
            finalSprite.alpha = 0
            let stages: [(CGFloat, CGFloat)] = [(91, 42), (65, 103), (53, 149)]
            for (index, stage) in stages.enumerated() {
                let end = CGPoint(x: index == 0 ? 0 : -3, y: stage.1)
                let orb = ball(diameter: stage.0, at: CGPoint(x: index == 1 ? 25 : -25, y: end.y + 20))
                orb.alpha = 0
                orb.setScale(0.8)
                artwork.addChild(orb)
                let arrival = SKAction.move(to: end, duration: 0.29)
                arrival.timingMode = .easeOut
                orb.run(.sequence([.wait(forDuration: Double(index) * 0.15),
                                   .group([arrival, .fadeIn(withDuration: 0.19), .scale(to: 1, duration: 0.29)]),
                                   .wait(forDuration: Double(2 - index) * 0.15 + 0.10),
                                   .fadeOut(withDuration: 0.23), .removeFromParent()]))
            }
            finalSprite.run(.sequence([.wait(forDuration: 0.64), .fadeIn(withDuration: 0.23)]))
            return artwork
        }
        let snowman = SKNode()
        snowman.addChild(oval(x: 0, y: 1, width: 54, height: 9, fill: color(0x55758b, alpha: 0.27)))
        let body = ball(diameter: 43, at: CGPoint(x: 0, y: 22))
        let middle = ball(diameter: 31, at: CGPoint(x: -0.6, y: 49))
        let head = ball(diameter: 25, at: CGPoint(x: -1.8, y: 70))
        snowman.addChild(body)
        snowman.addChild(middle)
        snowman.addChild(head)
        middle.zPosition = 2
        head.zPosition = 3

        let twigs = SKNode()
        for side in [-1.0, 1.0] {
            twigs.addChild(stroke([(11 * side, 45), (23 * side, 54), (30 * side, 62)],
                                  color: color(0x8a6050), width: 2.6))
            twigs.addChild(stroke([(23 * side, 54), (31 * side, 55)], color: color(0x8a6050), width: 1.8))
            twigs.addChild(stroke([(23 * side, 54), (23 * side, 61)], color: color(0x8a6050), width: 1.45))
        }
        twigs.zPosition = 1
        snowman.addChild(twigs)

        let face = SKNode()
        face.zPosition = 5
        for x in [-7.0, 1.0] {
            face.addChild(oval(x: x, y: 72, width: 2.8, height: 3.0, fill: color(0x233e50)))
        }
        face.addChild(oval(x: -9, y: 67, width: 4, height: 2.2, fill: color(0xf3a4a6, alpha: 0.77)))
        face.addChild(oval(x: 5, y: 67, width: 3.5, height: 2.2, fill: color(0xf3a4a6, alpha: 0.66)))
        face.addChild(polygon([(-4, 69.1), (8, 67), (-4, 65)], fill: color(0xe68b41)))
        for y in [53.0, 46.5, 39.8] {
            face.addChild(oval(x: 0, y: y, width: 3.1, height: 3.1, fill: color(0x355362)))
        }

        let scarf = stroke([(-13, 61), (-5, 58), (4, 58), (12, 61)], color: color(0xa83d57), width: 5.5)
        face.addChild(scarf)
        face.addChild(stroke([(7, 59), (11, 53), (12, 46)], color: color(0xbd4c64), width: 5.2))
        face.addChild(stroke([(10, 50), (14, 50)], color: color(0xf4c0b6), width: 1.1))
        face.addChild(stroke([(10, 47), (14, 47)], color: color(0xf4c0b6), width: 1.1))

        face.addChild(oval(x: -2, y: 80, width: 22, height: 17, fill: color(0x20706d)))
        face.addChild(box(x: -14, y: 76, w: 24, h: 4.3, radius: 2, fill: color(0x388d88)))
        for x in stride(from: -11.0, through: 7.0, by: 3) {
            face.addChild(stroke([(x, 77), (x + 1, 79)], color: color(0x84bdb0), width: 0.64))
        }
        face.addChild(oval(x: -3, y: 89, width: 6, height: 6, fill: color(0xf6dda7)))
        snowman.addChild(face)

        if !reducedMotion && build {
            let pieces = [body, middle, head, twigs, face]
            for (index, part) in pieces.enumerated() {
                let finalPosition = part.position
                part.alpha = 0
                part.position.y += CGFloat(26 + index * 3)
                let arrive = SKAction.move(to: finalPosition, duration: 0.34)
                arrive.timingMode = .easeOut
                part.run(.sequence([.wait(forDuration: Double(index) * 0.095),
                                    .group([arrive, .fadeIn(withDuration: 0.26)])]))
            }
        }
        return snowman
    }

    static func tree(reducedMotion: Bool) -> SKNode {
        if let texture = treeTexture { return decorationSprite(texture, height: 218, reducedMotion: reducedMotion) }
        let tree = SKNode()
        tree.addChild(oval(x: 0, y: 1, width: 53, height: 7, fill: color(0x4c6f83, alpha: 0.28)))
        tree.addChild(polygon([(-13, 12), (13, 12), (8, 1), (-8, 1)], fill: color(0xb8744f)))
        tree.addChild(box(x: -14, y: 10, w: 28, h: 4, radius: 1.2, fill: color(0xe2a371)))

        for tier in 0..<6 {
            let y = CGFloat(12 + tier * 10)
            let width = CGFloat(31 - tier * 4)
            let greenery = polygon([(-width, y), (-0.80 * width, y + 7), (-0.42 * width, y + 16),
                                    (0, y + 25), (0.41 * width, y + 15), (0.81 * width, y + 7),
                                    (width, y + 1), (0.49 * width, y - 1), (0.13 * width, y + 1),
                                    (-0.32 * width, y - 2)],
                                   fill: color(tier.isMultiple(of: 2) ? 0x225b52 : 0x2b6a59))
            greenery.zPosition = CGFloat(tier + 1)
            tree.addChild(greenery)
            for twig in 0..<7 {
                let x = width * (CGFloat(twig) / 3 - 1) * 0.85
                let height = y + 6 + (1 - abs(x) / width) * 4
                greenery.addChild(stroke([(x, height), (x * 0.76, height + 4)],
                                         color: color(0x7ab393, alpha: 0.56), width: 0.85))
            }
            greenery.addChild(stroke([(-width * 0.84, y + 3), (-width * 0.47, y + 4), (-width * 0.22, y + 7)],
                                     color: color(0xdceef2, alpha: 0.9), width: 2.7))
            if tier < 5 {
                let lights: [UInt32] = [0xffd486, 0xe890a1, 0xa3d9f5, 0xffe6a2]
                for light in 0..<4 {
                    let x = width * (CGFloat(light) * 0.41 - 0.67)
                    let y = y + CGFloat((tier * 3 + light * 7) % 9) + 3
                    let tint = color(lights[(tier + light) % lights.count])
                    let glow = SKSpriteNode(texture: flake, color: tint, size: CGSize(width: 15, height: 15))
                    glow.colorBlendFactor = 1
                    glow.position = CGPoint(x: x, y: y)
                    glow.alpha = 0.68
                    glow.blendMode = .add
                    greenery.addChild(glow)
                    greenery.addChild(oval(x: x, y: y, width: 3.1, height: 3.1, fill: tint))
                    if !reducedMotion {
                        glow.run(.repeatForever(.sequence([
                            .wait(forDuration: Double((light + tier * 3) % 7) * 0.14 + 0.22),
                            .fadeAlpha(to: 0.24, duration: 0.75), .fadeAlpha(to: 0.7, duration: 1.0)
                        ])))
                    }
                }
            }
        }
        let star = starShape(radius: 8, fill: color(0xffd982))
        star.position = CGPoint(x: 0, y: 93)
        star.zPosition = 10
        tree.addChild(star)
        tree.alpha = 0
        tree.run(.fadeIn(withDuration: reducedMotion ? 0.18 : 0.46))
        return tree
    }

    static func plow() -> SKNode {
        let vehicle = SKNode()
        vehicle.addChild(oval(x: 3, y: 2, width: 103, height: 8, fill: color(0x24364c, alpha: 0.38)))
        vehicle.addChild(box(x: -45, y: 7, w: 66, h: 19, radius: 6, fill: color(0xc86a3d)))
        vehicle.addChild(box(x: -42, y: 19, w: 61, h: 13, radius: 5, fill: color(0xf1a14d)))
        vehicle.addChild(polygon([(-27, 27), (-21, 47), (1, 47), (13, 30), (13, 24), (-27, 24)],
                                 fill: color(0xf4b052)))
        vehicle.addChild(polygon([(-20, 33), (-17, 43), (-2, 43), (5, 33)], fill: color(0x39546b)))
        vehicle.addChild(stroke([(-17, 42), (-7, 42), (-16, 34)], color: color(0x9fc3d5, alpha: 0.65), width: 1.2))
        vehicle.addChild(box(x: -24, y: 46, w: 29, h: 4, radius: 2, fill: color(0xffcd73)))
        vehicle.addChild(box(x: -14, y: 50, w: 8, h: 5, radius: 2, fill: color(0xffd773)))
        vehicle.addChild(stroke([(16, 21), (31, 12)], color: color(0x798994), width: 5))
        vehicle.addChild(polygon([(29, 6), (27, 23), (48, 29), (43, 7)], fill: color(0xacbec5),
                                 outline: color(0x5b7080), width: 1.4))
        vehicle.addChild(stroke([(29, 7), (43, 7)], color: color(0xffd873), width: 2.6))
        vehicle.addChild(polygon([(43, 7), (49, 20), (54, 16), (63, 7)], fill: color(0xcddeec)))
        vehicle.addChild(stroke([(43, 8), (49, 19), (55, 15)], color: color(0xf9fcff), width: 1.6))
        vehicle.addChild(oval(x: 18, y: 27, width: 4.6, height: 4.6, fill: color(0xffe8a7)))

        for x in [-32.0, 6.0] {
            let wheel = SKNode()
            wheel.position = CGPoint(x: x, y: 11)
            let tire = oval(x: 0, y: 0, width: 21, height: 21, fill: color(0x252d35))
            tire.strokeColor = color(0x555f65)
            wheel.addChild(tire)
            wheel.addChild(oval(x: 0, y: 0, width: 11, height: 11, fill: color(0x9ba6ac)))
            for i in 0..<5 {
                let angle = CGFloat(i) * .pi * 2 / 5
                wheel.addChild(stroke([(cos(angle) * 3, sin(angle) * 3), (cos(angle) * 8, sin(angle) * 8)],
                                      color: color(0x66717a), width: 1.15))
            }
            wheel.run(.repeatForever(.rotate(byAngle: -.pi * 2, duration: 0.51)))
            vehicle.addChild(wheel)
        }
        return vehicle
    }

    static func gondola() -> SKNode {
        let car = SKNode()
        car.addChild(stroke([(0, 0), (0, -14), (-8, -24)], color: color(0xbfc8cb), width: 2.8))
        car.addChild(oval(x: 0, y: 0, width: 7.5, height: 7.5, fill: color(0x3a4e5c)))
        car.addChild(box(x: -29, y: -56, w: 58, h: 34, radius: 9, fill: color(0x963f59)))
        car.addChild(box(x: -27, y: -52, w: 54, h: 27, radius: 7, fill: color(0xc65870)))
        car.addChild(box(x: -29, y: -26, w: 58, h: 6, radius: 3, fill: color(0xddecf0)))
        car.addChild(stroke([(-26, -48), (26, -48)], color: color(0xffd596), width: 1.2))
        for x in [-22.0, -7.0, 8.0] {
            car.addChild(box(x: x, y: -43, w: 13, h: 14, radius: 2.2, fill: color(0x46596a)))
            car.addChild(polygon([(x + 1, -42), (x + 1, -38), (x + 11, -30), (x + 11, -36)],
                                 fill: color(0xffd18d, alpha: 0.72)))
        }
        car.addChild(oval(x: 25, y: -45, width: 3.6, height: 3.6, fill: color(0xffe0aa)))
        return car
    }

    static func sleigh() -> SKNode {
        let convoy = SKNode()
        convoy.addChild(stroke([(-104, 10), (-56, 8), (-14, 3)], color: color(0xf2c775), width: 1.1))
        for (index, x) in [-114.0, -63.0].enumerated() {
            let deer = SKNode()
            deer.position = CGPoint(x: x, y: CGFloat(7 - 4 * index))
            let amber = color(0xcf8e60)
            let hide = color(0xa76847)
            deer.addChild(oval(x: 0, y: 0, width: 31, height: 14, fill: amber))
            deer.addChild(stroke([(-11, 1), (-16, 11), (-19, 13)], color: amber, width: 6))
            deer.addChild(oval(x: -20, y: 13, width: 13, height: 8, fill: amber))
            deer.addChild(oval(x: -15, y: 17, width: 4, height: 7, fill: hide))
            deer.addChild(oval(x: -21, y: 14, width: 2, height: 2, fill: color(0x201e24)))
            deer.addChild(oval(x: -26, y: 12, width: 4, height: 3, fill: color(index == 0 ? 0xfc725f : 0x4b3332)))
            deer.addChild(stroke([(-18, 17), (-20, 23), (-17, 29)], color: color(0xffd6a0), width: 1.6))
            deer.addChild(stroke([(-20, 22), (-24, 25), (-25, 29)], color: color(0xffd6a0), width: 1.4))
            deer.addChild(stroke([(-16, 18), (-13, 24), (-10, 27)], color: color(0xffd6a0), width: 1.5))
            deer.addChild(stroke([(-13, 23), (-14, 28)], color: color(0xffd6a0), width: 1.5))
            deer.addChild(stroke([(-9, -3), (-15, -10), (-20, -11)], color: hide, width: 3))
            deer.addChild(stroke([(-5, -4), (-9, -12), (-15, -15)], color: amber, width: 2.6))
            deer.addChild(stroke([(9, -3), (15, -9), (20, -9)], color: amber, width: 2.9))
            deer.addChild(stroke([(11, -2), (17, -6), (21, -4)], color: hide, width: 2.4))
            deer.addChild(stroke([(13, 2), (19, 7)], color: hide, width: 3))
            deer.addChild(stroke([(-16, 8), (-12, 2)], color: color(0xc54c5a), width: 2.0))
            let flutter = SKAction.sequence([.moveBy(x: 0, y: 3.4, duration: 0.39),
                                              .moveBy(x: 0, y: -3.4, duration: 0.39)])
            deer.run(.sequence([.wait(forDuration: Double(index) * 0.18), .repeatForever(flutter)]))
            convoy.addChild(deer)
        }

        let sled = SKNode()
        sled.addChild(stroke([(-26, -5), (-30, -9), (-27, -14), (-19, -15), (43, -15), (47, -10)],
                              color: color(0xeabd68), width: 3.5))
        sled.addChild(stroke([(-13, -12), (-9, -3)], color: color(0xeabd68), width: 2.7))
        sled.addChild(stroke([(30, -13), (34, -3)], color: color(0xeabd68), width: 2.7))
        sled.addChild(oval(x: 5, y: 15, width: 20, height: 28, fill: color(0xb7344d)))
        sled.addChild(oval(x: 0, y: 35, width: 12, height: 13, fill: color(0xf7cda5)))
        sled.addChild(oval(x: -1, y: 31, width: 11, height: 9, fill: color(0xf3f2ed)))
        sled.addChild(polygon([(-7, 38), (-4, 49), (9, 47), (10, 43), (5, 39)], fill: color(0xcc4561)))
        sled.addChild(stroke([(-7, 39), (6, 40)], color: color(0xfff2e4), width: 2.5))
        sled.addChild(oval(x: 10, y: 45, width: 4, height: 4, fill: color(0xfff2e4)))
        let present = gift()
        present.position = CGPoint(x: 30, y: 10)
        present.setScale(0.76)
        sled.addChild(present)
        sled.addChild(polygon([(-27, 12), (-18, 10), (-14, 2), (25, 5), (44, 16), (44, 0),
                               (38, -6), (-17, -6), (-23, -1)], fill: color(0xa03a58)))
        sled.addChild(stroke([(-26, 12), (-17, 9), (-12, 2), (24, 4), (43, 15)], color: color(0xffd48a), width: 2))
        sled.addChild(stroke([(-15, -3), (2, -2), (16, 0), (25, -1), (38, 4)], color: color(0xd87978), width: 1.2))
        convoy.addChild(sled)
        return convoy
    }

    static func gift() -> SKNode {
        let gift = SKNode()
        gift.addChild(oval(x: 0, y: 0, width: 31, height: 5, fill: color(0x31435d, alpha: 0.34)))
        gift.addChild(box(x: -13, y: 1, w: 26, h: 19, radius: 2, fill: color(0xb34562)))
        gift.addChild(box(x: -15, y: 16, w: 30, h: 5, radius: 1.4, fill: color(0xe78087)))
        gift.addChild(box(x: -2.4, y: 1, w: 4.8, h: 20, radius: 0.7, fill: color(0xffcf77)))
        gift.addChild(stroke([(0, 21), (-7, 22), (-8, 26), (-4, 27), (0, 21), (7, 23), (8, 27), (4, 28), (0, 21)],
                             color: color(0xffd583), width: 1.65))
        return gift
    }

    static func stackedSnowballs(_ count: Int) -> SKNode {
        let group = SKNode()
        group.addChild(ball(diameter: 61, at: CGPoint(x: 0, y: 30)))
        if count >= 2 {
            let top = ball(diameter: 46, at: CGPoint(x: -2, y: 74))
            top.zPosition = 1
            group.addChild(top)
        }
        return group
    }

    static func lightStrand(width: CGFloat, height: CGFloat, animated: Bool) -> SKNode {
        let strand = SKNode()
        let sectionWidth = width / max(1, (width / 245).rounded())
        let wire = CGMutablePath()
        func position(_ x: CGFloat) -> CGPoint {
            CGPoint(x: x, y: height - 9 - abs(sin(.pi * x / sectionWidth)) * 17)
        }
        wire.move(to: position(0))
        let stepCount = max(2, Int(width / 4))
        for step in 1...stepCount {
            wire.addLine(to: position(width * CGFloat(step) / CGFloat(stepCount)))
        }
        let cable = SKShapeNode(path: wire)
        cable.strokeColor = color(0x395349, alpha: 0.82)
        cable.lineWidth = 1.4
        strand.addChild(cable)

        let count = max(1, Int(width / 33))
        let colors: [UInt32] = [0xffcc71, 0xff7f81, 0xffe39f, 0x80e5bc, 0xff9f63, 0x8bdcf9]
        for index in 0..<count {
            let tint = color(colors[index % colors.count])
            let bulbs = SKNode()
            bulbs.position = position(width * (CGFloat(index) + 0.5) / CGFloat(count))
            bulbs.zRotation = sin(CGFloat(index) * 0.61) * 0.21
            let halo = SKSpriteNode(texture: weatherTextures[2], color: tint, size: CGSize(width: 32, height: 30))
            halo.colorBlendFactor = 1
            halo.blendMode = .add
            halo.position.y = -6
            halo.alpha = 0.58
            bulbs.addChild(halo)
            bulbs.addChild(oval(x: 0, y: -7, width: 7.6, height: 11.5, fill: tint))
            bulbs.addChild(oval(x: -1.3, y: -5, width: 2.5, height: 5.0, fill: .white.withAlphaComponent(0.74)))
            bulbs.addChild(box(x: -2.5, y: -2.3, w: 5, h: 3.2, radius: 1, fill: color(0x527360)))
            if animated {
                let delay = Double(index % 7) * 0.19
                halo.run(.sequence([.wait(forDuration: delay), .repeatForever(.sequence([
                    .fadeAlpha(to: 0.31, duration: 1.0 + delay), .fadeAlpha(to: 0.72, duration: 1.2 + delay)
                ]))]))
            }
            strand.addChild(bulbs)
        }
        return strand
    }

    private static func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(calibratedRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func texture(side: Int, draw: (CGContext, CGFloat) -> Void) -> SKTexture {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(context, CGFloat(side))
        let texture = SKTexture(cgImage: context.makeImage()!)
        texture.filteringMode = .linear
        return texture
    }

    private static func ball(diameter: CGFloat, at position: CGPoint) -> SKSpriteNode {
        let node = SKSpriteNode(texture: snowball, size: CGSize(width: diameter, height: diameter))
        node.position = position
        return node
    }

    private static func oval(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, fill: NSColor) -> SKShapeNode {
        let node = SKShapeNode(ellipseOf: CGSize(width: width, height: height))
        node.position = CGPoint(x: x, y: y)
        node.fillColor = fill
        node.strokeColor = .clear
        return node
    }

    private static func box(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
                            radius: CGFloat, fill: NSColor) -> SKShapeNode {
        let node = SKShapeNode(rect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius)
        node.fillColor = fill
        node.strokeColor = .clear
        return node
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)], fill: NSColor,
                                outline: NSColor = .clear, width: CGFloat = 0) -> SKShapeNode {
        let node = stroke(points, color: outline, width: width, closed: true)
        node.fillColor = fill
        return node
    }

    private static func stroke(_ points: [(CGFloat, CGFloat)], color: NSColor,
                               width: CGFloat, closed: Bool = false) -> SKShapeNode {
        let path = CGMutablePath()
        if let first = points.first {
            path.move(to: CGPoint(x: first.0, y: first.1))
            for (x, y) in points.dropFirst() { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        if closed { path.closeSubpath() }
        let node = SKShapeNode(path: path)
        node.strokeColor = color
        node.lineWidth = width
        node.lineCap = .round
        node.lineJoin = .round
        return node
    }

    private static func starShape(radius: CGFloat, fill: NSColor) -> SKShapeNode {
        let points = (0..<10).map { offset -> (CGFloat, CGFloat) in
            let angle = CGFloat(offset) * .pi / 5 + .pi / 2
            let length = offset.isMultiple(of: 2) ? radius : radius * 0.47
            return (cos(angle) * length, sin(angle) * length)
        }
        return polygon(points, fill: fill)
    }
}
