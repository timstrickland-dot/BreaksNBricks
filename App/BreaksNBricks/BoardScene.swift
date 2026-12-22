import BrickCore
import GameSession
import SpriteKit
import UIKit

/// Draws the board: the station wall, bricks, rings, balls, the launcher, the
/// aim preview and the warning strip. It only draws `BrickCore`'s state; it
/// never decides anything.
///
/// Each frame, the time since the last frame goes to the model, which runs
/// the ticks it adds up to (ticks follow real time, not the frame rate).
final class BoardScene: SKScene {
    let model: GameModel

    /// The drawn ball size the scene last built, to rebuild when it changes.
    private var drawnBallScale: Double = 0
    /// The palette the scene last drew, to redraw when another is picked.
    private var drawnPalette: PaletteChoice?

    private var lastUpdate: TimeInterval?
    private let wallLayer = SKNode()
    private let brickLayer = SKNode()
    private let previewLayer = SKNode()
    private let ballLayer = SKNode()
    private var brickNodes: [CellPosition: SKNode] = [:]
    private var drawnCells: [CellPosition: Cell] = [:]
    private var ballNodes: [SKSpriteNode] = []
    private var ballTexture = SKTexture()
    private let launcher = SKShapeNode()
    // The bomb blast effect: see `syncBlasts`.
    private let sweepLayer = SKNode()
    private var seenLogEntries = 0
    private var blastDelays: [CellPosition: TimeInterval] = [:]
    private var ghostBricks: [SKNode] = []
    // The feel pass: see `syncFeel`.
    private var feelSeenEntries = 0
    private var departedBricks: [CellPosition: UIColor] = [:]
    private let sweepTexture = BoardScene.makeSweepTexture()
    private let watchTheGap = SKLabelNode()
    private var drawnPreview: PreviewKey?

    private struct PreviewKey: Equatable {
        var aim: Int
        var launchX: Int64
        var turn: Int
    }

    init(model: GameModel) {
        self.model = model
        super.init(size: CGSize(width: 378, height: 462))
        scaleMode = .resizeFill
        backgroundColor = Palette.wall
        for (layer, z) in [(wallLayer, 0.0), (brickLayer, 1.0), (previewLayer, 2.0), (sweepLayer, 2.5), (ballLayer, 3.0)] {
            layer.zPosition = z
            addChild(layer)
        }
        launcher.zPosition = 4
        watchTheGap.zPosition = 1.5
        addChild(launcher)
        addChild(watchTheGap)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) { fatalError("not used") }

    // MARK: Geometry

    /// Scene points per simulation unit.
    private var scale: CGFloat { size.width / CGFloat(model.play.board.width) }

    private func point(_ v: Vec2) -> CGPoint { CGPoint(x: CGFloat(v.x) * scale, y: CGFloat(v.y) * scale) }

    private func rect(_ r: Rect) -> CGRect {
        CGRect(x: CGFloat(r.minX) * scale, y: CGFloat(r.minY) * scale,
               width: CGFloat(r.maxX - r.minX) * scale, height: CGFloat(r.maxY - r.minY) * scale)
    }

    private var cellSize: CGFloat { CGFloat(model.play.board.unitsPerCell) * scale }

    // MARK: Frames

    override func didChangeSize(_ oldSize: CGSize) {
        guard size.width > 0 else { return }
        buildStaticParts()
        brickNodes.values.forEach { $0.removeFromParent() }
        brickNodes = [:]
        drawnCells = [:]
        drawnPreview = nil
        sync()
    }

    override func update(_ currentTime: TimeInterval) {
        if let last = lastUpdate {
            model.elapse(.seconds(max(0, currentTime - last)))
        }
        lastUpdate = currentTime
        sync()
    }

    private func sync() {
        guard size.width > 0 else { return }
        if drawnBallScale != model.ballDrawScale { buildStaticParts() } // the debug size control moved
        if drawnPalette != PaletteSettings.shared.choice { // the palette picker moved
            drawnPalette = PaletteSettings.shared.choice
            backgroundColor = Palette.wall
            buildStaticParts()
            brickNodes.values.forEach { $0.removeFromParent() }
            brickNodes = [:]
            drawnCells = [:]
        }
        syncBlasts() // before the bricks, which still need the old board to show the blast's victims
        syncBricks()
        syncFeel() // after the bricks, so a hit brick's new picture can flash
        syncBalls()
        syncLauncher()
        syncPreview()
        watchTheGap.isHidden = !model.session.watchTheGap
    }

    // MARK: Wall and warning strip

    private func buildStaticParts() {
        wallLayer.removeAllChildren()
        let board = model.play.board
        // Wall tiles: half-cell tiles with grout between them.
        let tile = cellSize / 2
        let grout: CGFloat = 1
        let path = CGMutablePath()
        var y: CGFloat = cellSize
        while y < size.height {
            var x: CGFloat = 0
            while x < size.width {
                path.addRect(CGRect(x: x + grout / 2, y: y + grout / 2, width: tile - grout, height: tile - grout))
                x += tile
            }
            y += tile
        }
        let tiles = SKShapeNode(path: path)
        tiles.fillColor = Palette.wallTile
        tiles.strokeColor = .clear
        wallLayer.addChild(tiles)

        // The warning row: the yellow platform edge, with tactile dots.
        let strip = rect(board.rect(of: CellPosition(row: board.warningRow, column: 1)))
        let stripRect = CGRect(x: 0, y: strip.minY, width: size.width, height: strip.height)
        let edge = SKShapeNode(rect: stripRect)
        edge.fillColor = Palette.platformYellow
        edge.strokeColor = .clear
        wallLayer.addChild(edge)
        let dots = CGMutablePath()
        let spacing = strip.height / 4
        var dy = stripRect.minY + spacing / 2
        while dy < stripRect.maxY {
            var dx = spacing / 2
            while dx < stripRect.maxX {
                dots.addEllipse(in: CGRect(x: dx - 1.6, y: dy - 1.6, width: 3.2, height: 3.2))
                dx += spacing
            }
            dy += spacing
        }
        let bumps = SKShapeNode(path: dots)
        bumps.fillColor = UIColor(white: 0, alpha: 0.18)
        bumps.strokeColor = .clear
        wallLayer.addChild(bumps)

        watchTheGap.text = "Watch the gap"
        watchTheGap.fontName = "HelveticaNeue-Bold"
        watchTheGap.fontSize = strip.height * 0.42
        watchTheGap.fontColor = .black
        watchTheGap.verticalAlignmentMode = .center
        watchTheGap.position = CGPoint(x: stripRect.midX, y: stripRect.midY)
        watchTheGap.name = "watchTheGap"

        // A ball: white with subtle shading, drawn larger than its physics size.
        drawnBallScale = model.ballDrawScale
        let r = CGFloat(model.physics.constants.ballRadius) * scale * CGFloat(model.ballDrawScale)
        let image = UIGraphicsImageRenderer(size: CGSize(width: r * 4, height: r * 4)).image { context in
            let colors = [UIColor.white.cgColor, UIColor(white: 0.82, alpha: 1).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            context.cgContext.addEllipse(in: CGRect(x: 0, y: 0, width: r * 4, height: r * 4))
            context.cgContext.clip()
            context.cgContext.drawRadialGradient(gradient, startCenter: CGPoint(x: r * 1.5, y: r * 1.5), startRadius: 0,
                                                 endCenter: CGPoint(x: r * 2, y: r * 2), endRadius: r * 2, options: [])
        }
        ballTexture = SKTexture(image: image)
        ballNodes.forEach { $0.removeFromParent() }
        ballNodes = []

        launcher.path = CGPath(ellipseIn: CGRect(x: -r * 1.15, y: -r * 1.15, width: r * 2.3, height: r * 2.3), transform: nil)
        launcher.fillColor = Palette.launcher
        launcher.strokeColor = UIColor(white: 1, alpha: 0.35)
        launcher.lineWidth = 1
    }

    // MARK: Bricks and rings

    private func syncBricks() {
        let board = model.play.board
        for p in board.positions {
            let cell = board[p]
            guard drawnCells[p] != cell else { continue }
            if case .brick(let old)? = drawnCells[p] { departedBricks[p] = color(of: old) }
            if let delay = blastDelays.removeValue(forKey: p), let victim = brickNodes[p] {
                // A blasted brick stays up until the sweep reaches it, then flashes white and goes.
                brickNodes[p] = nil
                hold(victim, at: p, until: delay, on: board)
            } else {
                brickNodes[p]?.removeFromParent()
                brickNodes[p] = nil
            }
            drawnCells[p] = cell
            guard let node = makeNode(for: cell, at: p, on: board) else { continue }
            brickLayer.addChild(node)
            brickNodes[p] = node
        }
    }

    private func makeNode(for cell: Cell, at p: CellPosition, on board: Board) -> SKNode? {
        let frame = rect(board.rect(of: p))
        let tile = frame.insetBy(dx: 1, dy: 1) // grout between tiles
        switch cell {
        case .empty:
            return nil
        case .ring:
            let ringRadius = CGFloat(model.physics.constants.ringRadius) * scale
            let line = max(2, ringRadius * 0.24)
            // The outer edge sits at the pickup size, so what shows is what counts.
            let ring = SKShapeNode(circleOfRadius: ringRadius - line / 2)
            ring.position = CGPoint(x: frame.midX, y: frame.midY)
            ring.strokeColor = .white
            ring.fillColor = .clear
            ring.lineWidth = line
            ring.name = "ring \(p)"
            return ring
        case .brick(let brick):
            let node = SKNode()
            node.name = "brick \(p)"
            let color = Palette.brick(health: brick.health, weakest: model.weakestBrick, toughest: model.toughestBrick)
            var labelAt = CGPoint(x: tile.midX, y: tile.midY)
            var shapePath = CGPath(rect: tile, transform: nil)
            switch brick.kind {
            case .plain:
                node.addChild(filled(CGPath(rect: tile, transform: nil), color))
            case .triangle(let o):
                let (corner, a, b) = triangleCorners(o, tile)
                let path = CGMutablePath()
                path.addLines(between: [corner, a, b])
                path.closeSubpath()
                shapePath = path
                node.addChild(filled(path, color))
                // The number sits toward the right-angle corner.
                labelAt = CGPoint(x: tile.midX + (corner.x - tile.midX) * 0.45, y: tile.midY + (corner.y - tile.midY) * 0.45)
            case .bomb(let shape):
                node.addChild(filled(CGPath(rect: tile, transform: nil), Palette.bomb))
                node.addChild(stripes(for: shape, in: tile))
            }
            let flash = SKShapeNode(path: shapePath) // white overlay for the hit flash
            flash.name = "flash"
            flash.fillColor = .white
            flash.strokeColor = .clear
            flash.alpha = 0
            node.addChild(flash)
            let label = SKLabelNode(text: "\(brick.health)")
            label.name = "label"
            label.fontName = "HelveticaNeue-Bold"
            label.fontSize = tile.width * (brick.health >= 100 ? 0.32 : 0.38)
            label.fontColor = .white
            label.verticalAlignmentMode = .center
            label.position = labelAt
            node.addChild(label)
            return node
        }
    }

    private func filled(_ path: CGPath, _ color: UIColor) -> SKShapeNode {
        let shape = SKShapeNode(path: path)
        shape.fillColor = color
        shape.strokeColor = .clear
        return shape
    }

    /// The right-angle corner, then the other two corners.
    private func triangleCorners(_ o: TriangleOrientation, _ r: CGRect) -> (CGPoint, CGPoint, CGPoint) {
        let bl = CGPoint(x: r.minX, y: r.minY), br = CGPoint(x: r.maxX, y: r.minY)
        let tl = CGPoint(x: r.minX, y: r.maxY), tr = CGPoint(x: r.maxX, y: r.maxY)
        switch o {
        case .bottomLeft: return (bl, br, tl)
        case .bottomRight: return (br, bl, tr)
        case .topLeft: return (tl, bl, tr)
        case .topRight: return (tr, br, tl)
        }
    }

    /// White edge stripes showing the blast: top and bottom for a row, left and
    /// right for a column, all four edges for a cross, corner brackets for 3 x 3.
    private func stripes(for shape: BlastShape, in r: CGRect) -> SKShapeNode {
        let w = max(2, r.width * 0.09)
        let inset = r.width * 0.12
        let path = CGMutablePath()
        let top = CGRect(x: r.minX + inset, y: r.maxY - w * 1.6, width: r.width - 2 * inset, height: w)
        let bottom = CGRect(x: r.minX + inset, y: r.minY + w * 0.6, width: r.width - 2 * inset, height: w)
        let left = CGRect(x: r.minX + w * 0.6, y: r.minY + inset, width: w, height: r.height - 2 * inset)
        let right = CGRect(x: r.maxX - w * 1.6, y: r.minY + inset, width: w, height: r.height - 2 * inset)
        switch shape {
        case .row: path.addRects([top, bottom])
        case .column: path.addRects([left, right])
        case .cross: path.addRects([top, bottom, left, right])
        default:
            let arm = r.width * 0.26
            for (cx, cy, sx, sy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0),
                                     (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
                let x0 = cx + CGFloat(sx) * w * 0.6, y0 = cy + CGFloat(sy) * w * 0.6
                path.addRect(CGRect(x: min(x0, x0 + CGFloat(sx) * arm), y: min(y0, y0 + CGFloat(sy) * w), width: arm, height: w))
                path.addRect(CGRect(x: min(x0, x0 + CGFloat(sx) * w), y: min(y0, y0 + CGFloat(sy) * arm), width: w, height: arm))
            }
        }
        let node = SKShapeNode(path: path)
        node.fillColor = .white
        node.strokeColor = .clear
        return node
    }

    /// A brick's fill color (bombs are charcoal).
    private func color(of brick: Brick) -> UIColor {
        if case .bomb = brick.kind { return Palette.bomb }
        return Palette.brick(health: brick.health, weakest: model.weakestBrick, toughest: model.toughestBrick)
    }

    // MARK: Feel

    /// Feedback on hits, breaks and rings
    /// from the event log, restrained and flat: a white flash and a pop of the
    /// number on a hit brick, a few small shards when a brick breaks, a ring
    /// that pops when taken, and an eased drop when the wall descends. Also
    /// haptics and (off by default) quiet sounds. Visual only: it reads the
    /// log and never feeds anything back. Ticks skipped by End turn get none
    /// of it, and Reduce Motion keeps only the flash.
    private func syncFeel() {
        defer { departedBricks = [:] }
        let feel = FeelSettings.shared
        let log = model.play.log
        if log.count < feelSeenEntries { feelSeenEntries = 0 } // a new play (retry)
        feelSeenEntries = max(feelSeenEntries, min(model.effectsSkippedThrough, log.count))
        guard log.count > feelSeenEntries else { return }
        let fresh = log[feelSeenEntries...]
        feelSeenEntries = log.count
        guard feel.master else { return }

        var hits: [CellPosition] = [], breaks: [CellPosition] = [], rings: [CellPosition] = []
        var bombs = 0
        var descended = false
        for entry in fresh {
            switch entry {
            case .ball(.board(let event)):
                switch event.kind {
                case .damaged(let p, _): if hits.count < 60, !hits.contains(p) { hits.append(p) }
                case .broken(let p), .blasted(let p, _): breaks.append(p)
                case .ringCollected(let p): rings.append(p)
                case .bombFired: bombs += 1
                }
            case .turnResolved(_, _, let resolution): descended = resolution.descended
            default: break
            }
        }

        // Haptics and sound: one of each per frame, the strongest event wins.
        if feel.hapticsOn {
            if bombs > 0 { FeelHaptics.shared.play(.bomb, strength: feel.hapticStrength) }
            else if !rings.isEmpty { FeelHaptics.shared.play(.ring, strength: feel.hapticStrength) }
            else if !breaks.isEmpty { FeelHaptics.shared.play(.brickBreak, strength: feel.hapticStrength) }
        }
        if feel.soundOn {
            if !rings.isEmpty { FeelSound.shared.play(.ring) }
            if !breaks.isEmpty { FeelSound.shared.play(.brickBreak) } else if !hits.isEmpty { FeelSound.shared.play(.hit) }
        }

        guard feel.visualOn else { return }
        let strength = min(max(feel.visualStrength, 0.1), 1)
        let still = UIAccessibility.isReduceMotionEnabled
        let board = model.play.board

        if descended && !still { // the wall steps down one row: ease it
            brickLayer.removeAction(forKey: "descent")
            brickLayer.position.y = cellSize
            let ease = SKAction.moveTo(y: 0, duration: 0.22)
            ease.timingMode = .easeOut
            brickLayer.run(ease, withKey: "descent")
        }
        // Positions in the log are from before any descent this frame.
        guard !descended, model.play.phase == .volley else { return }

        for p in hits.prefix(FeelSettings.maxHitFlashesPerFrame) {
            guard let node = brickNodes[p] else { continue }
            if let flash = node.childNode(withName: "flash") as? SKShapeNode {
                flash.removeAllActions()
                flash.alpha = CGFloat(0.16 + 0.5 * strength)
                flash.run(.fadeAlpha(to: 0, duration: 0.12))
            }
            if !still, let label = node.childNode(withName: "label") { // the number ticks down with a pop
                label.setScale(CGFloat(1 + 0.6 * strength))
                label.run(.scale(to: 1, duration: 0.14))
            }
        }
        if !still {
            for p in breaks.prefix(FeelSettings.maxBurstsPerFrame) {
                let frame = rect(board.rect(of: p))
                burst(at: CGPoint(x: frame.midX, y: frame.midY), color: departedBricks[p] ?? .white, strength: strength)
            }
            for p in rings.prefix(6) {
                let frame = rect(board.rect(of: p))
                popRing(at: CGPoint(x: frame.midX, y: frame.midY))
            }
        }
    }

    /// A few small flat shards in the brick's color that fall and fade.
    private func burst(at center: CGPoint, color: UIColor, strength: Double) {
        guard sweepLayer.children.count < FeelSettings.maxShardsOnScreen else { return }
        for _ in 0..<Int(3 + 5 * strength) {
            let size = cellSize * CGFloat((0.09 + 0.07 * strength) * Double.random(in: 0.7...1.2))
            let shard = SKShapeNode(rectOf: CGSize(width: size, height: size))
            shard.fillColor = color
            shard.strokeColor = .clear
            shard.position = center
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let distance = cellSize * CGFloat.random(in: 0.3...0.8)
            let life = Double.random(in: 0.36...0.54)
            shard.run(.sequence([
                .group([
                    .moveBy(x: cos(angle) * distance, y: sin(angle) * distance - cellSize * 0.8, duration: life),
                    .rotate(byAngle: CGFloat.random(in: -3...3), duration: life),
                    .sequence([.wait(forDuration: life * 0.4), .fadeOut(withDuration: life * 0.6)]),
                ]),
                .removeFromParent(),
            ]))
            sweepLayer.addChild(shard)
        }
    }

    /// A white ring that grows and fades where a ring was taken.
    private func popRing(at center: CGPoint) {
        let radius = CGFloat(model.physics.constants.ringRadius) * scale
        let pop = SKShapeNode(circleOfRadius: radius)
        pop.strokeColor = .white
        pop.fillColor = .clear
        pop.lineWidth = max(2, radius * 0.24)
        pop.position = center
        pop.run(.sequence([
            .group([.scale(to: 2.1, duration: 0.26), .fadeOut(withDuration: 0.26)]),
            .removeFromParent(),
        ]))
        sweepLayer.addChild(pop)
    }

    // MARK: Bomb blast

    /// When a bomb fires, a soft white
    /// band slides outward from it along each row or column it blasts, and
    /// the bricks it removes flash white as the band reaches them. In a chain,
    /// each bomb's band starts when the one before reaches it. Calm, no glow
    /// or particles. Visual only: it reads the simulation's event log and
    /// never feeds anything back. With Reduce Motion on, only the flash stays.
    private func syncBlasts() {
        let log = model.play.log
        if log.count < seenLogEntries { // a new play (retry)
            seenLogEntries = 0
            sweepLayer.removeAllChildren()
            clearGhosts()
        }
        // "End turn" played its ticks in no visible time: no sweeps or flashes for them.
        seenLogEntries = max(seenLogEntries, min(model.effectsSkippedThrough, log.count))
        let fresh = log[seenLogEntries...]
        seenLogEntries = log.count
        if model.play.phase != .volley { // the wall is about to move; don't leave ghosts behind
            blastDelays = [:]
            clearGhosts()
        }
        let kinds: [BoardEvent.Kind] = fresh.compactMap { if case .ball(.board(let event)) = $0 { event.kind } else { nil } }
        guard kinds.contains(where: { if case .bombFired = $0 { true } else { false } }) else { return }

        let plan = BlastPlan.make(from: kinds) { position in
            if case .brick(let brick)? = drawnCells[position], case .bomb(let shape) = brick.kind { shape } else { nil }
        }
        let still = UIAccessibility.isReduceMotionEnabled
        let perStep = BombBlastLook.secondsPerCell * blastTimeScale
        if model.play.phase == .volley { // after the volley the wall moves at once, so only the sweep plays
            for flash in plan.flashes { blastDelays[flash.cell] = still ? 0 : Double(flash.step) * perStep }
        }
        guard !still else { return }
        for sweep in plan.sweeps {
            for ray in sweep.shape.rays where ray != CellOffset(rows: 0, columns: 0) {
                addSweep(from: sweep.origin, along: ray, startingAfter: Double(sweep.startStep) * perStep, perStep: perStep)
            }
        }
    }

    /// How much to stretch the effect's timing: shorter when playback runs
    /// faster than normal, longer when slower, within limits so it stays visible.
    private var blastTimeScale: Double {
        let speed = model.session.speed
        let rate = Double(speed.ticksPerSecond * (model.session.fastForward ? speed.fastForwardMultiplier : 1))
        return min(max(Double(PlaybackSpeed.standard.ticksPerSecond) / rate, BombBlastLook.shortestScale), BombBlastLook.longestScale)
    }

    private func addSweep(from origin: CellPosition, along ray: CellOffset, startingAfter delay: TimeInterval, perStep: TimeInterval) {
        let board = model.play.board
        var last = origin, steps = 0
        while true {
            let next = CellPosition(row: last.row + ray.rows, column: last.column + ray.columns)
            guard board.contains(next) else { break }
            last = next
            steps += 1
        }
        guard steps > 0 else { return }
        func center(_ p: CellPosition) -> CGPoint {
            let frame = rect(board.rect(of: p))
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        let from = center(origin), to = center(last)
        let band = SKSpriteNode(texture: sweepTexture)
        band.size = CGSize(width: cellSize * BombBlastLook.bandLengthInCells, height: cellSize * BombBlastLook.bandThicknessInCells)
        band.zRotation = atan2(to.y - from.y, to.x - from.x)
        band.position = from
        band.alpha = 0
        let travel = Double(steps) * perStep
        let fadeIn = BombBlastLook.fadeInSeconds * (perStep / BombBlastLook.secondsPerCell)
        band.run(.sequence([
            .wait(forDuration: delay),
            .group([
                .move(to: to, duration: travel),
                .sequence([
                    .fadeAlpha(to: BombBlastLook.bandPeakAlpha, duration: fadeIn),
                    .wait(forDuration: max(0, travel * 0.5 - fadeIn)),
                    .fadeAlpha(to: 0, duration: travel * 0.5),
                ]),
            ]),
            .removeFromParent(),
        ]))
        sweepLayer.addChild(band)
    }

    /// Keeps a blasted brick's picture up for `delay` seconds, then flashes it
    /// white briefly and takes it away.
    private func hold(_ victim: SKNode, at p: CellPosition, until delay: TimeInterval, on board: Board) {
        let tile = rect(board.rect(of: p)).insetBy(dx: 1, dy: 1)
        let flash = SKShapeNode(rect: tile)
        flash.fillColor = .white
        flash.strokeColor = .clear
        flash.alpha = 0
        victim.addChild(flash)
        let scale = blastTimeScale
        let rise = BombBlastLook.flashRiseSeconds * scale, hold = BombBlastLook.flashHoldSeconds * scale
        flash.run(.sequence([.wait(forDuration: delay), .fadeAlpha(to: 0.95, duration: rise)]))
        victim.run(.sequence([.wait(forDuration: delay + rise + hold), .removeFromParent()]))
        ghostBricks.removeAll { $0.parent == nil }
        ghostBricks.append(victim)
    }

    private func clearGhosts() {
        ghostBricks.forEach { $0.removeFromParent() }
        ghostBricks = []
    }

    /// A soft band: bright in the middle, fading out along its length and its width.
    private static func makeSweepTexture() -> SKTexture {
        let size = CGSize(width: 96, height: 24)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let clear = UIColor.white.withAlphaComponent(0).cgColor
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [clear, UIColor.white.cgColor, clear] as CFArray, locations: [0, 0.5, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
            cg.setBlendMode(.destinationIn)
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
        return SKTexture(image: image)
    }

    // MARK: Balls and launcher

    private func syncBalls() {
        let inPlay = model.play.balls.filter(\.inPlay)
        while ballNodes.count < inPlay.count {
            let node = SKSpriteNode(texture: ballTexture)
            let d = CGFloat(model.physics.constants.ballRadius) * scale * CGFloat(model.ballDrawScale) * 2
            node.size = CGSize(width: d, height: d)
            ballLayer.addChild(node)
            ballNodes.append(node)
        }
        for (i, node) in ballNodes.enumerated() {
            if i < inPlay.count {
                node.isHidden = false
                node.position = point(inPlay[i].position)
            } else {
                node.isHidden = true
            }
        }
    }

    /// The launcher is just the ball on the platform; the ball count is on a
    /// sign in the bottom bar (UI doc, Oct 22).
    private func syncLauncher() {
        launcher.position = point(model.session.launcherPosition)
    }

    // MARK: Aim preview

    private func syncPreview() {
        let session = model.session
        let key = session.preview != nil ? PreviewKey(aim: session.aimIndex, launchX: model.play.launchX, turn: model.play.turn) : nil
        guard key != drawnPreview else { return }
        drawnPreview = key
        previewLayer.removeAllChildren()
        guard key != nil, let preview = session.preview else { return }

        // Small white dots along the path, fading with distance.
        let points = preview.points.map(point)
        let spacing = cellSize / 3
        var dots: [CGPoint] = []
        var carry: CGFloat = spacing
        for (a, b) in zip(points, points.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            var along = spacing - carry
            while along <= length {
                let t = along / length
                dots.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                along += spacing
            }
            carry = length - (along - spacing)
            if dots.count >= 90 { break }
        }
        let shown = dots.prefix(90)
        for (i, p) in shown.dropFirst().enumerated() {
            let dot = SKShapeNode(circleOfRadius: max(1.5, cellSize * 0.045))
            dot.fillColor = .white
            dot.strokeColor = .clear
            dot.alpha = 1 - 0.85 * CGFloat(i) / CGFloat(max(shown.count, 1))
            dot.position = p
            previewLayer.addChild(dot)
        }
    }
}


/// The bomb blast effect's look and timing, in one place (keep
/// the duration and band width tunable).
enum BombBlastLook {
    /// Seconds per cell the band travels, so a full row of 9 takes about a quarter second.
    static let secondsPerCell: TimeInterval = 0.028
    /// The band's length and thickness, in cells.
    static let bandLengthInCells: CGFloat = 1.6
    static let bandThicknessInCells: CGFloat = 0.62
    static let bandPeakAlpha: CGFloat = 0.55
    static let fadeInSeconds: TimeInterval = 0.04
    /// How a blasted brick flashes: seconds to turn white, then seconds held white before it goes.
    static let flashRiseSeconds: TimeInterval = 0.04
    static let flashHoldSeconds: TimeInterval = 0.05
    /// Timing scales with playback speed (normal speed is 1), within these limits.
    static let shortestScale: Double = 0.4
    static let longestScale: Double = 2
}
