/// Ball movement and swept collision.
///
/// A ball is a circle of radius R. Instead of testing a circle against shapes,
/// collision tests the ball's center point against each shape grown by R. For
/// a brick, that grown shape is made of:
/// - each flat face, pushed out by R along its normal, and
/// - a circle of radius R around each corner.
/// The earliest contact with any of these is the earliest contact with the
/// brick. Walls are lines moved in by R.
///
/// **Swept collision.** Each tick, the ball's straight path is checked against
/// every surface it is moving toward. The earliest contact wins, the ball moves
/// to it, bounces, and the rest of the tick continues from there, so several
/// contacts can happen in one tick and a ball can never skip past a surface.
/// Only bricks near the ball's path this tick are checked.
///
/// **Contact times** are whole numbers of subticks
/// (`SimulationConstants.subticksPerTick` per tick), rounded up from the exact
/// time. Surfaces reached in the same subtick are the same moment.
///
/// **Integer methods:**
/// - A ball can sit a unit or two past a surface after rounding (contact
///   points on slanted faces and corners aren't snapped). If it is past a
///   surface by no more than `contactTolerance` and moving into it, it touches
///   it now (time 0), so it can't slip through. (Caught by the random stress
///   test: a ball bouncing between a slanted face and a flat face below it,
///   1 unit past the slanted face, went straight into the triangle.)
/// - Flat walls and brick faces (horizontal and vertical): the time is the
///   distance to the face over the speed toward it, rounded up. The ball is
///   then placed exactly on the face; its other coordinate comes from the
///   movement, rounded down (`floorDiv`), and the same rounded value decides
///   whether the contact landed on the face.
/// - Diagonal faces: with N = (±1, ±1) pointing out of the face, the face line
///   pushed out by R is N·q = N·a + D, where D = R√2 rounded down (the integer
///   square root of 2R²). Time is (N·p − line) over the rate −N·v, rounded up.
///   The contact point is not snapped onto the line, so it can sit a unit or
///   two inside it.
/// - Corners: solve |p + v·t − c|² = R² for the earlier root,
///   t = (−b − √(b² − a·k)) / a with a = v·v, b = (p − c)·v and
///   k = |p − c|² − R². The square root is `integerSquareRoot` (rounded down),
///   which makes the time slightly late, never early; the time is then
///   rounded up to a subtick. A ball already touching or overlapping a corner
///   and moving toward it hits at time 0. A ball exactly grazing (one root) does
///   not count as a hit.
///
/// **Normals** are aim table indices. A face's is fixed by its orientation. A
/// corner's is the direction from the corner to the ball's center at contact,
/// snapped to the table (`AimTable.nearestIndex`).
///
/// **Reflection.** Surfaces hit at the same moment that face the same
/// direction (same normal index, like the two faces of a flat seam) count as
/// one surface, and the ball reflects off it normally. If the surfaces face
/// two or more different directions (a pocket), the ball reverses, straight
/// back the way it came. Then the anti-stall rule applies.
///
/// **Ignoring a surface just hit.** After a bounce, the surfaces involved are
/// ignored until the ball's center is more than `contactTolerance` from them.
/// That stops a rounding error from registering the same surface twice in
/// zero time. A later bounce off something else replaces the list: by then the
/// ball has turned, and if it is heading back into an earlier surface (in a
/// narrow V between two faces, say) that is a new hit, not the same one.
///
/// **Damage.** One contact moment damages at most one brick. If several bricks
/// qualify, the brick in the physically lower row (larger row number) takes it,
/// then the lower column number. The hit, and any bomb chain it sets off, is
/// fully resolved on the board before the ball moves on (`Board.hit`).
///
/// **Rings** never change the ball's path. Along each straight stretch of the
/// path (up to the next bounce or the end of the tick), every ring the ball
/// touches is taken, in time order, ties in reading order. A ball touches a
/// ring when the circles meet: center distance at most R plus the ring radius,
/// found with the same integer quadratic as a corner. A ball that already
/// overlaps a ring takes it at once, whichever way it is moving.
public struct BallPhysics: Sendable {
    public let constants: SimulationConstants
    public let table: AimTable
    /// R√2 rounded down: how far a diagonal face's line moves out, in N·p units.
    let diagonalOffset: Int64

    public init(constants: SimulationConstants = .v1, table: AimTable = .standard) {
        precondition(table.stepsPerQuadrant == constants.aimStepsPerQuadrant, "aim table doesn't match the constants")
        precondition(table.stepsPerQuadrant % 2 == 0, "diagonal normals need an even number of steps per quadrant")
        self.constants = constants
        self.table = table
        diagonalOffset = integerSquareRoot(2 * constants.ballRadius * constants.ballRadius)
    }

    /// A ball resting on the floor at `x`, clamped between the walls, ready to launch
    /// in direction `aimIndex` (after the anti-stall rule).
    public func launchedBall(id: Int, x: Int64, aimIndex: Int, board: Board) -> Ball {
        let r = constants.ballRadius
        let clampedX = min(max(x, r), board.width - r)
        let direction = table.applyingAntiStall(aimIndex, minimumSteps: constants.minimumAngleSteps, atLaunch: true)
        return Ball(id: id, position: Vec2(clampedX, r), direction: direction)
    }

    /// Moves a ball through one tick, bouncing off everything it touches.
    ///
    /// When `applyEffects` is true, hits damage bricks (and fire bombs) and rings
    /// are taken, on `board`, before the ball moves on, so a brick broken early
    /// in a tick no longer deflects later in it. The aim preview passes false
    /// and a copy of the board; the path is the same either way, apart from
    /// bricks that break.
    ///
    /// Everything that happens is appended to `log` in the order it happened:
    /// rings taken along a stretch of the path, then the contact that ends the
    /// stretch, then what that contact's hit did to the board.
    public func advance(_ ball: inout Ball, tick: Int, board: inout Board, applyEffects: Bool, log: inout [BallEvent]) {
        guard ball.inPlay else { return }
        let ticks = constants.subticksPerTick
        var elapsed: Int64 = 0
        var bounces = 0

        while true {
            ball.ignoring.removeAll { !isTouching($0, ball.position, board: board) }
            let v = table.direction(ball.direction)
            let hits = earliestHits(from: ball.position, velocity: v, within: ticks - elapsed,
                                    board: board, ignoring: ball.ignoring)
            if applyEffects {
                let stretch = hits.first?.time ?? (ticks - elapsed)
                for (t, ring) in ringsTouched(from: ball.position, velocity: v, within: stretch, board: board) {
                    board[ring] = .empty
                    log.append(.board(BoardEvent(tick: tick, subtick: elapsed + t, ballID: ball.id, kind: .ringCollected(ring))))
                }
            }
            guard let s = hits.first?.time else {
                ball.position += moved(v, subticks: ticks - elapsed)
                ball.ignoring.removeAll { !isTouching($0, ball.position, board: board) }
                return
            }

            var p = ball.position + moved(v, subticks: s)
            for h in hits {
                if let x = h.fixedX { p.x = x }
                if let y = h.fixedY { p.y = y }
            }
            ball.position = p
            elapsed += s
            let surfaces = hits.map(\.surface)

            if surfaces.contains(.floor) {
                ball.inPlay = false
                ball.ignoring = []
                log.append(.contact(Contact(tick: tick, subtick: elapsed, ballID: ball.id, position: p,
                                            surfaces: surfaces, brickHit: nil)))
                return
            }

            let normals = hits.map { h in h.normalIndex ?? table.nearestIndex(to: p - h.cornerPoint!) }
            ball.direction = reflected(ball.direction, normals: normals)
            ball.ignoring = surfaces

            let brickHit = Self.brickToDamage(among: hits.compactMap(\.brick))
            log.append(.contact(Contact(tick: tick, subtick: elapsed, ballID: ball.id, position: p,
                                        surfaces: surfaces, brickHit: brickHit)))
            if applyEffects, let target = brickHit {
                for kind in board.hit(target, damage: constants.damagePerHit) {
                    log.append(.board(BoardEvent(tick: tick, subtick: elapsed, ballID: ball.id, kind: kind)))
                }
            }

            bounces += 1
            precondition(bounces <= 64, "ball \(ball.id) bounced more than 64 times in tick \(tick)")
        }
    }

    /// `advance`, with contacts and board events split into separate lists.
    public func advance(_ ball: inout Ball, tick: Int, board: inout Board, applyEffects: Bool,
                        contacts: inout [Contact], events: inout [BoardEvent]) {
        var log: [BallEvent] = []
        advance(&ball, tick: tick, board: &board, applyEffects: applyEffects, log: &log)
        for entry in log {
            switch entry {
            case .contact(let c): contacts.append(c)
            case .board(let e): events.append(e)
            }
        }
    }

    /// `advance`, keeping only the contacts.
    public func advance(_ ball: inout Ball, tick: Int, board: inout Board, applyEffects: Bool, contacts: inout [Contact]) {
        var events: [BoardEvent] = []
        advance(&ball, tick: tick, board: &board, applyEffects: applyEffects, contacts: &contacts, events: &events)
    }

    // MARK: Reflection

    /// The direction after bouncing off surfaces with these normals (aim table
    /// indices) at the same moment.
    func reflected(_ direction: Int, normals: [Int]) -> Int {
        precondition(!normals.isEmpty, "a reflection needs at least one surface")
        let half = table.count / 2
        let d: Int
        if normals.allSatisfy({ $0 == normals[0] }) {
            d = 2 * normals[0] + half - direction // mirror about the surface
        } else {
            d = direction + half                  // a pocket: straight back
        }
        return table.applyingAntiStall(table.wrap(d), minimumSteps: constants.minimumAngleSteps)
    }

    /// The tie-break for bricks hit at the same moment: larger row number, then smaller column.
    static func brickToDamage(among bricks: [CellPosition]) -> CellPosition? {
        bricks.min { a, b in a.row != b.row ? a.row > b.row : a.column < b.column }
    }

    // MARK: Finding contacts

    struct Hit {
        var time: Int64
        /// Nil for a corner, whose normal depends on the contact point.
        var normalIndex: Int?
        var cornerPoint: Vec2?
        var surface: Surface
        var brick: CellPosition?
        var fixedX: Int64?
        var fixedY: Int64?
    }

    func moved(_ v: Vec2, subticks s: Int64) -> Vec2 {
        let ticks = constants.subticksPerTick
        return Vec2(floorDiv(v.x * s, ticks), floorDiv(v.y * s, ticks))
    }

    /// Subticks until a coordinate moving at `speed` per tick goes from `from` to
    /// `to`, rounded up. A coordinate already past `to` by no more than
    /// `contactTolerance` and still moving that way is touching: time 0.
    /// Nil if it is moving away, not moving, or further past.
    func timeToReach(_ from: Int64, _ to: Int64, speed: Int64) -> Int64? {
        let d = to - from
        let ticks = constants.subticksPerTick
        let tol = constants.contactTolerance
        if speed > 0 && d >= -tol { return d > 0 ? ceilDiv(d * ticks, speed) : 0 }
        if speed < 0 && d <= tol { return d < 0 ? ceilDiv(-d * ticks, -speed) : 0 }
        return nil
    }

    /// All contacts at the earliest moment within `limit` subticks, in a fixed
    /// order: walls, then bricks in reading order, each brick's faces before its corners.
    func earliestHits(from p: Vec2, velocity v: Vec2, within limit: Int64, board: Board,
                      ignoring: [Surface] = []) -> [Hit] {
        var best = limit + 1
        var hits: [Hit] = []
        func consider(_ hit: Hit?) {
            guard let hit, hit.time <= limit, !ignoring.contains(hit.surface) else { return }
            if hit.time < best {
                best = hit.time
                hits = [hit]
            } else if hit.time == best {
                hits.append(hit)
            }
        }

        let r = constants.ballRadius
        consider(verticalHit(p, v, x: r, normalIndex: 0, along: nil, surface: .leftWall))
        consider(verticalHit(p, v, x: board.width - r, normalIndex: table.count / 2, along: nil, surface: .rightWall))
        consider(horizontalHit(p, v, y: board.height - r, normalIndex: 3 * table.count / 4, along: nil, surface: .topWall))
        consider(horizontalHit(p, v, y: r, normalIndex: table.count / 4, along: nil, surface: .floor))

        for pos in cellsNear(from: p, to: p + moved(v, subticks: limit), board: board) {
            guard case .brick(let brick) = board[pos] else { continue }
            let rect = board.rect(of: pos)
            for face in BrickGeometry.faces(brick.kind, rect: rect, table: table)
            where !isCovered(face.face, of: pos, board: board) {
                consider(faceHit(p, v, face, at: pos))
            }
            for corner in BrickGeometry.cornerGeometry(brick.kind, rect: rect, table: table)
            where !isSmoothed(corner, of: pos, board: board) {
                consider(cornerHit(p, v, corner, at: pos))
            }
        }
        return hits
    }

    /// Cells whose grown shape the ball's path from `a` to `b` could touch, in reading order.
    func cellsNear(from a: Vec2, to b: Vec2, board: Board) -> [CellPosition] {
        let margin = constants.ballRadius + constants.contactTolerance
        let cell = board.unitsPerCell
        let minX = min(a.x, b.x) - margin, maxX = max(a.x, b.x) + margin
        let minY = min(a.y, b.y) - margin, maxY = max(a.y, b.y) + margin
        let firstColumn = max(1, Int(floorDiv(minX, cell)) + 1)
        let lastColumn = min(board.columns, Int(floorDiv(maxX, cell)) + 1)
        // Row r spans y from (rows - r) * cell up to (rows - r + 1) * cell.
        let firstRow = max(1, board.rows - Int(floorDiv(maxY, cell)))
        let lastRow = min(board.rows, board.rows - Int(floorDiv(minY, cell)))
        guard firstColumn <= lastColumn, firstRow <= lastRow else { return [] }
        return (firstRow...lastRow).flatMap { r in
            (firstColumn...lastColumn).map { c in CellPosition(row: r, column: c) }
        }
    }

    func faceHit(_ p: Vec2, _ v: Vec2, _ face: FaceGeometry, at pos: CellPosition) -> Hit? {
        let r = constants.ballRadius
        let surface = Surface.brickFace(pos, face.face)
        switch face.face {
        case .bottom:
            return horizontalHit(p, v, y: face.a.y - r, normalIndex: face.normalIndex, along: face.a.x...face.b.x,
                                 surface: surface, brick: pos)
        case .top:
            return horizontalHit(p, v, y: face.a.y + r, normalIndex: face.normalIndex, along: face.a.x...face.b.x,
                                 surface: surface, brick: pos)
        case .left:
            return verticalHit(p, v, x: face.a.x - r, normalIndex: face.normalIndex, along: face.a.y...face.b.y,
                               surface: surface, brick: pos)
        case .right:
            return verticalHit(p, v, x: face.a.x + r, normalIndex: face.normalIndex, along: face.a.y...face.b.y,
                               surface: surface, brick: pos)
        case .diagonal:
            return diagonalHit(p, v, face, surface: surface, brick: pos)
        }
    }

    /// A hit on a horizontal line at height `y`, spanning `along` in x (nil for the whole width).
    func horizontalHit(_ p: Vec2, _ v: Vec2, y: Int64, normalIndex: Int, along: ClosedRange<Int64>?,
                       surface: Surface, brick: CellPosition? = nil) -> Hit? {
        guard v.dot(table.direction(normalIndex)) < 0, let t = timeToReach(p.y, y, speed: v.y) else { return nil }
        if let along, !along.contains(p.x + moved(v, subticks: t).x) { return nil }
        return Hit(time: t, normalIndex: normalIndex, surface: surface, brick: brick, fixedY: y)
    }

    /// A hit on a vertical line at `x`, spanning `along` in y (nil for the whole height).
    func verticalHit(_ p: Vec2, _ v: Vec2, x: Int64, normalIndex: Int, along: ClosedRange<Int64>?,
                     surface: Surface, brick: CellPosition? = nil) -> Hit? {
        guard v.dot(table.direction(normalIndex)) < 0, let t = timeToReach(p.x, x, speed: v.x) else { return nil }
        if let along, !along.contains(p.y + moved(v, subticks: t).y) { return nil }
        return Hit(time: t, normalIndex: normalIndex, surface: surface, brick: brick, fixedX: x)
    }

    /// The outward direction (±1, ±1) of a diagonal face.
    func diagonalSigns(_ face: FaceGeometry) -> Vec2 {
        let n = table.direction(face.normalIndex)
        return Vec2(n.x.signum(), n.y.signum())
    }

    func diagonalHit(_ p: Vec2, _ v: Vec2, _ face: FaceGeometry, surface: Surface, brick: CellPosition) -> Hit? {
        let n = diagonalSigns(face)
        let line = n.dot(face.a) + diagonalOffset
        let rate = n.dot(v)
        let gap = n.dot(p) - line
        // N·p is √2 times the distance, so twice the tolerance in these units.
        guard rate < 0, gap >= -2 * constants.contactTolerance else { return nil }
        let t = gap > 0 ? ceilDiv(gap * constants.subticksPerTick, -rate) : 0
        let c = p + moved(v, subticks: t)
        guard alongDiagonal(face, c, slack: 0) else { return nil }
        return Hit(time: t, normalIndex: face.normalIndex, surface: surface, brick: brick)
    }

    /// Whether a point's position along a diagonal face (its projection on the
    /// face direction) lies within the face, give or take `slack`.
    func alongDiagonal(_ face: FaceGeometry, _ q: Vec2, slack: Int64) -> Bool {
        let n = diagonalSigns(face)
        let tangent = Vec2(-n.y, n.x)
        let ta = tangent.dot(face.a), tb = tangent.dot(face.b)
        let t = tangent.dot(q)
        return t >= min(ta, tb) - slack && t <= max(ta, tb) + slack
    }

    func cornerHit(_ p: Vec2, _ v: Vec2, _ corner: CornerGeometry, at pos: CellPosition) -> Hit? {
        guard let t = timeToTouch(p, v, center: corner.point, radius: constants.ballRadius, pickup: false) else {
            return nil
        }
        return Hit(time: t, normalIndex: nil, cornerPoint: corner.point,
                   surface: .brickCorner(pos, corner.corner), brick: pos)
    }

    /// Subticks until the ball's center comes within `radius` of `center`,
    /// rounded up: the earlier root of |p + v·t − c|² = radius².
    ///
    /// For a bounce (`pickup` false), a ball already within the radius touches
    /// at 0 only if it is moving toward the center, and an exact graze (a single
    /// root) doesn't count, since it wouldn't turn the ball. For a pickup, a ball
    /// already within the radius touches at 0 whichever way it moves, and an
    /// exact graze counts: touching means the distance is at most the radius.
    func timeToTouch(_ p: Vec2, _ v: Vec2, center: Vec2, radius: Int64, pickup: Bool) -> Int64? {
        let d = p - center
        let a = v.dot(v)
        let b = d.dot(v)
        let k = d.lengthSquared - radius * radius
        if k <= 0 { return (b < 0 || pickup) ? 0 : nil }
        guard b < 0 else { return nil }
        let discriminant = b * b - a * k
        guard discriminant > 0 || (pickup && discriminant == 0) else { return nil }
        let root = integerSquareRoot(discriminant)
        return ceilDiv((-b - root) * constants.subticksPerTick, a)
    }

    /// Rings the ball touches within `limit` subticks, earliest first, ties in reading order.
    func ringsTouched(from p: Vec2, velocity v: Vec2, within limit: Int64, board: Board) -> [(Int64, CellPosition)] {
        let reach = constants.ballRadius + constants.ringRadius
        var found: [(Int64, CellPosition)] = []
        for pos in cellsNear(from: p, to: p + moved(v, subticks: limit), board: board) where board[pos] == .ring {
            let r = board.rect(of: pos)
            let center = Vec2((r.minX + r.maxX) / 2, (r.minY + r.maxY) / 2)
            if let t = timeToTouch(p, v, center: center, radius: reach, pickup: true), t <= limit {
                found.append((t, pos))
            }
        }
        return found.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
    }

    // MARK: Hidden faces and corners

    /// Whether a neighboring brick covers this whole side, so a ball can't reach it.
    func isCovered(_ side: BrickFace, of pos: CellPosition, board: Board) -> Bool {
        guard side != .diagonal else { return false }
        let o = BrickGeometry.offset(across: side)
        let n = CellPosition(row: pos.row + o.rows, column: pos.column + o.columns)
        guard board.contains(n), case .brick(let neighbor) = board[n] else { return false }
        return BrickGeometry.fullSides(neighbor.kind).contains(BrickGeometry.opposite(side))
    }

    /// Whether a corner sits in the middle of a straight edge: a neighboring
    /// brick has a face with the same normal as one of this corner's faces,
    /// starting at this corner. Then the edge runs straight through it (a flat
    /// seam acts as one wall) and the corner can't be hit on its own.
    func isSmoothed(_ corner: CornerGeometry, of pos: CellPosition, board: Board) -> Bool {
        for dr in -1...1 {
            for dc in -1...1 where dr != 0 || dc != 0 {
                let n = CellPosition(row: pos.row + dr, column: pos.column + dc)
                guard board.contains(n), case .brick(let neighbor) = board[n] else { continue }
                for face in BrickGeometry.faces(neighbor.kind, rect: board.rect(of: n), table: table)
                where (face.a == corner.point || face.b == corner.point) && corner.faceNormals.contains(face.normalIndex) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: Touching

    /// Whether the ball's center is still within `contactTolerance` of a surface
    /// (or inside it). A surface whose brick is gone is not touching.
    func isTouching(_ surface: Surface, _ p: Vec2, board: Board) -> Bool {
        let r = constants.ballRadius
        let tol = constants.contactTolerance
        switch surface {
        case .leftWall: return p.x - r <= tol
        case .rightWall: return board.width - r - p.x <= tol
        case .topWall: return board.height - r - p.y <= tol
        case .floor: return p.y - r <= tol
        case .brickFace(let pos, let side):
            guard case .brick(let brick) = board[pos],
                  let face = BrickGeometry.faces(brick.kind, rect: board.rect(of: pos), table: table)
                      .first(where: { $0.face == side }) else { return false }
            switch side {
            case .bottom: return face.a.y - r - p.y <= tol && (face.a.x - tol...face.b.x + tol).contains(p.x)
            case .top: return p.y - (face.a.y + r) <= tol && (face.a.x - tol...face.b.x + tol).contains(p.x)
            case .left: return face.a.x - r - p.x <= tol && (face.a.y - tol...face.b.y + tol).contains(p.y)
            case .right: return p.x - (face.a.x + r) <= tol && (face.a.y - tol...face.b.y + tol).contains(p.y)
            case .diagonal:
                // N·p is √2 times the distance, so the tolerance scales by 2 to stay generous.
                let gap = diagonalSigns(face).dot(p) - (diagonalSigns(face).dot(face.a) + diagonalOffset)
                return gap <= 2 * tol && alongDiagonal(face, p, slack: 2 * tol)
            }
        case .brickCorner(let pos, let corner):
            guard case .brick = board[pos] else { return false }
            let c = BrickGeometry.point(corner, of: board.rect(of: pos))
            return (p - c).lengthSquared <= (r + tol) * (r + tol)
        }
    }
}

/// A ball in the simulation.
public struct Ball: Hashable, Sendable {
    /// Launch order, from 0. Balls are always processed in this order.
    public let id: Int
    public var position: Vec2
    /// Index into the aim table.
    public var direction: Int
    public var inPlay: Bool
    /// Surfaces just bounced off, ignored until the ball stops touching them.
    public var ignoring: [Surface]

    public init(id: Int, position: Vec2, direction: Int, inPlay: Bool = true, ignoring: [Surface] = []) {
        self.id = id
        self.position = position
        self.direction = direction
        self.inPlay = inPlay
        self.ignoring = ignoring
    }
}

/// Something a ball can bounce off or land on.
public enum Surface: Hashable, Sendable {
    case leftWall, rightWall, topWall, floor
    case brickFace(CellPosition, BrickFace)
    case brickCorner(CellPosition, CellCorner)
}

/// One thing that happened to one ball during `BallPhysics.advance`.
public enum BallEvent: Hashable, Sendable {
    case contact(Contact)
    case board(BoardEvent)
}

/// One contact moment for one ball: everything it touched in the same subtick.
public struct Contact: Hashable, Sendable {
    public var tick: Int
    /// Subticks into the tick when the contact happened.
    public var subtick: Int64
    public var ballID: Int
    /// The ball's center at the contact.
    public var position: Vec2
    public var surfaces: [Surface]
    /// The brick this contact damages (or would damage, in a preview), after the tie-break.
    public var brickHit: CellPosition?
}
