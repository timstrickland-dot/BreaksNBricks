import Foundation
import Testing
@testable import BrickCore

/// Triangles, brick corners, same-moment ties and the
/// ignore-until-not-touching rule. Geometry as in BallPhysicsTests: cells are
/// 4096 units, R = 512, r5c5 spans x 16384...20480 and y 24576...28672 and its
/// center is (18432, 26624).
@Suite struct TriangleCornerTieTests {
    let physics = BallPhysics()
    let table = AimTable.standard
    let r: Int64 = 512
    let width: Int64 = 9 * 4096
    let height: Int64 = 11 * 4096
    let center = Vec2(18432, 26624)
    let pos = CellPosition(row: 5, column: 5)

    func emptyBoard() -> Board { Board(rows: 11, columns: 9, unitsPerCell: 4096) }
    func triangle(_ o: TriangleOrientation, _ health: Int = 5) -> Cell { .brick(Brick(.triangle(o), health: health)) }

    /// Advances one ball until its first contact (or it lands).
    func firstContact(_ ball: inout Ball, on board: inout Board, maxTicks: Int = 200) -> Contact? {
        var contacts: [Contact] = []
        for tick in 0..<maxTicks where ball.inPlay && contacts.isEmpty {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts)
        }
        return contacts.first
    }

    func diagonalNormal(_ o: TriangleOrientation) -> Int {
        BrickGeometry.faces(.triangle(o), rect: emptyBoard().rect(of: pos), table: table).first { $0.face == .diagonal }!.normalIndex
    }

    // MARK: Shape data

    @Test func faceNormalsPointOutward() {
        let rect = emptyBoard().rect(of: pos)
        let expected: [BrickFace: (Int64, Int64)] = [.bottom: (0, -1), .top: (0, 1), .left: (-1, 0), .right: (1, 0)]
        for face in BrickGeometry.faces(.plain, rect: rect, table: table) {
            let n = table.direction(face.normalIndex)
            #expect((n.x.signum(), n.y.signum()) == expected[face.face]!, "\(face.face)")
        }
        // Each diagonal points away from the triangle's right-angle corner.
        let away: [TriangleOrientation: (Int64, Int64)] =
            [.bottomLeft: (1, 1), .bottomRight: (-1, 1), .topLeft: (1, -1), .topRight: (-1, -1)]
        for o in TriangleOrientation.allCases {
            let n = table.direction(diagonalNormal(o))
            #expect((n.x.signum(), n.y.signum()) == away[o]!, "\(o)")
            #expect(abs(n.x) == abs(n.y), "\(o) is 45 degrees")
        }
    }

    @Test func trianglesHaveTwoLegsADiagonalAndThreeCorners() {
        let rect = emptyBoard().rect(of: pos)
        for o in TriangleOrientation.allCases {
            let faces = BrickGeometry.faces(.triangle(o), rect: rect, table: table)
            #expect(faces.count == 3)
            #expect(faces.filter { $0.face == .diagonal }.count == 1)
            let corners = BrickGeometry.cornerGeometry(.triangle(o), rect: rect, table: table)
            #expect(corners.count == 3)
            #expect(corners.allSatisfy { $0.faceNormals.count == 2 }, "two faces meet at every corner of \(o)")
        }
    }

    // MARK: Triangles (regression: each orientation)



    @Test func triangleLegsBehaveLikeSquareFaces() {
        for o in TriangleOrientation.allCases {
            let rect = emptyBoard().rect(of: pos)
            for leg in BrickGeometry.faces(.triangle(o), rect: rect, table: table) where leg.face != .diagonal {
                var board = emptyBoard()
                board[pos] = triangle(o)
                let n = table.direction(leg.normalIndex)
                let mid = Vec2((leg.a.x + leg.b.x) / 2, (leg.a.y + leg.b.y) / 2)
                let start = mid + Vec2(n.x.signum() * 1536, n.y.signum() * 1536)
                var ball = Ball(id: 0, position: start, direction: table.wrap(leg.normalIndex + 720))
                let contact = firstContact(&ball, on: &board)
                #expect(contact?.surfaces == [.brickFace(pos, leg.face)], "\(o) \(leg.face)")
                #expect(table.direction(ball.direction).dot(n) > 0, "\(o) \(leg.face): moving away after the bounce")
            }
        }
    }


    // MARK: Corners

    @Test func cornerHitReflectsAlongTheCornerToCenterVector() {
        // Straight up, 256 units left of r5c5's left edge: it misses the bottom
        // face and grazes the bottom-left corner.
        var board = emptyBoard()
        board[pos] = Make.plain(5)
        let corner = Vec2(16384, 24576)
        var ball = Ball(id: 0, position: Vec2(16384 - 256, 24576 - 2048), direction: 360)
        let contact = firstContact(&ball, on: &board)
        #expect(contact?.surfaces == [.brickCorner(pos, .bottomLeft)])
        #expect(contact?.brickHit == pos)
        #expect(board[pos] == Make.plain(4))

        // Independent check in floating point: the contact is R from the corner,
        // and the new direction is the reflection of straight up about the
        // corner-to-center normal, to within one table step.
        guard let c = contact?.position else { return }
        let dx = Double(c.x - corner.x), dy = Double(c.y - corner.y)
        #expect(abs((dx * dx + dy * dy).squareRoot() - 512) <= 3)
        let length = (dx * dx + dy * dy).squareRoot()
        let (nx, ny) = (dx / length, dy / length)
        let (vx, vy) = (0.0, 1.0)
        let dot = vx * nx + vy * ny
        let (rx, ry) = (vx - 2 * dot * nx, vy - 2 * dot * ny)
        var degrees = atan2(ry, rx) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        let expected = Int((degrees * 4).rounded())
        let steps = abs(table.wrap(ball.direction - expected + 720) - 720)
        #expect(steps <= 1, "got \(ball.direction), expected about \(expected)")
    }

    @Test func cornersInsideAFlatSeamAreSmoothedButPinchCornersAreNot() {
        var board = emptyBoard()
        board[5, 3] = Make.plain(1)
        board[5, 4] = Make.plain(1)
        let rect = board.rect(of: CellPosition(row: 5, column: 3))
        let corners = BrickGeometry.cornerGeometry(.plain, rect: rect, table: table)
        let at = { (c: CellCorner) in corners.first { $0.corner == c }! }
        let left = CellPosition(row: 5, column: 3)
        #expect(physics.isSmoothed(at(.bottomRight), of: left, board: board))
        #expect(physics.isSmoothed(at(.topRight), of: left, board: board))
        #expect(!physics.isSmoothed(at(.bottomLeft), of: left, board: board))

        // Diagonal neighbors only touch at a point: both corners stay.
        var pinch = emptyBoard()
        pinch[5, 5] = Make.plain(1)
        pinch[6, 6] = Make.plain(1)
        let upper = BrickGeometry.cornerGeometry(.plain, rect: pinch.rect(of: pos), table: table).first { $0.corner == .bottomRight }!
        let lowerPos = CellPosition(row: 6, column: 6)
        let lower = BrickGeometry.cornerGeometry(.plain, rect: pinch.rect(of: lowerPos), table: table).first { $0.corner == .topLeft }!
        #expect(!physics.isSmoothed(upper, of: pos, board: pinch))
        #expect(!physics.isSmoothed(lower, of: lowerPos, board: pinch))
    }

    // MARK: Same-moment ties (regression: simultaneous wall and brick contact)



    @Test func anyMixOfDifferentFacingSurfacesReverses() {
        // Two, three, or a face plus a corner: all reverse.
        for normals in [[0, 360], [0, 360, 180], [1080, 1080, 0], [1080, 1100]] {
            #expect(physics.reflected(300, normals: normals) == table.wrap(300 + 720), "\(normals)")
        }
    }

    @Test func aSingleSurfaceMirrors() {
        // Straight up off a downward-facing face comes straight down; 10 degrees
        // off a left-facing wall leaves at 170 degrees.
        #expect(physics.reflected(360, normals: [1080]) == 1080)
        #expect(physics.reflected(40, normals: [720]) == 680)
    }

    @Test func reflectionOfOpposingNormalsReverses() {
        #expect(physics.reflected(300, normals: [0, 720]) == table.wrap(300 + 720))
    }

    @Test func duplicateNormalsCountOnce() {
        // Two coplanar faces (a flat seam) reflect like one.
        #expect(physics.reflected(360, normals: [1080, 1080]) == physics.reflected(360, normals: [1080]))
    }

    // MARK: Ignoring a surface just hit

    @Test func aBounceIgnoresTheSurfaceUntilTheBallLeavesIt() {
        // A side-wall contact exactly at the end of a tick: the wall is still
        // touching when the tick ends, so it is still ignored; one tick later
        // the ball has moved 724 units off and it is dropped.
        var board = emptyBoard()
        var ball = Ball(id: 0, position: Vec2(width - r - 724, 20000), direction: 180)
        var contacts: [Contact] = []
        physics.advance(&ball, tick: 0, board: &board, applyEffects: true, contacts: &contacts)
        #expect(contacts.map(\.subtick) == [1024])
        #expect(ball.ignoring == [.rightWall])
        physics.advance(&ball, tick: 1, board: &board, applyEffects: true, contacts: &contacts)
        #expect(ball.ignoring.isEmpty)
        #expect(contacts.count == 1)
    }

    @Test func anIgnoredSurfaceCantBeHitEvenWhileTouchingAndApproaching() {
        // Rounding can leave a ball touching a surface and still heading into it
        // right after a bounce. The rule: no second hit in zero time.
        let board = emptyBoard()
        let atWall = Vec2(width - r, 20000)
        let into = table.direction(180)
        let fresh = physics.earliestHits(from: atWall, velocity: into, within: 1024, board: board)
        #expect(fresh.first?.surface == .rightWall && fresh.first?.time == 0)
        let ignored = physics.earliestHits(from: atWall, velocity: into, within: 1024, board: board, ignoring: [.rightWall])
        #expect(!ignored.contains { $0.surface == .rightWall })
    }

    @Test func touchingRespectsTheTolerance() {
        var board = emptyBoard()
        board[pos] = Make.plain(5)
        let faceY: Int64 = 24576 - r
        #expect(physics.isTouching(.brickFace(pos, .bottom), Vec2(18432, faceY), board: board))
        #expect(physics.isTouching(.brickFace(pos, .bottom), Vec2(18432, faceY - 4), board: board))
        #expect(!physics.isTouching(.brickFace(pos, .bottom), Vec2(18432, faceY - 5), board: board))
        #expect(physics.isTouching(.leftWall, Vec2(r + 4, 1000), board: board))
        #expect(!physics.isTouching(.leftWall, Vec2(r + 5, 1000), board: board))
        board[pos] = .empty
        #expect(!physics.isTouching(.brickFace(pos, .bottom), Vec2(18432, faceY), board: board))
    }

    // MARK: A ball a unit or two past a surface

    @Test func aBallSlightlyPastAFlatFaceAndMovingIntoItHitsItNow() {
        // r5c5's bottom face line (pushed out by R) is at y 24064. Up to the
        // contact tolerance past it, moving up: an immediate hit, snapped back
        // onto the line. Further past: treated as behind the face.
        for (past, hits) in [(Int64(0), true), (2, true), (4, true), (5, false)] {
            var board = emptyBoard()
            board[pos] = Make.plain(5)
            let found = physics.earliestHits(from: Vec2(18432, 24064 + past), velocity: table.direction(360),
                                             within: 1024, board: board)
            let face = found.first { $0.surface == .brickFace(pos, .bottom) }
            #expect((face?.time == 0) == hits, "\(past) past")
            if hits { #expect(face?.fixedY == 24064) }
        }
    }

    @Test func aBallSlightlyPastADiagonalFaceAndMovingIntoItHitsItNow() {
        // A bottom-left triangle's slanted face pushed out by R: x + y = 45780
        // (45056 + 724). Up to twice the tolerance in x + y units past it,
        // moving down-left into it: an immediate hit.
        for (past, hits) in [(Int64(0), true), (4, true), (8, true), (9, false)] {
            var board = emptyBoard()
            board[pos] = triangle(.bottomLeft)
            let p = Vec2(18432 + 1000, 45780 - 18432 - 1000 - past)
            let found = physics.earliestHits(from: p, velocity: table.direction(900), within: 1024, board: board)
            let face = found.first { $0.surface == .brickFace(pos, .diagonal) }
            #expect((face?.time == 0) == hits, "\(past) past")
        }
    }
}

/// Seeded random boards and shots, checked every tick with independent
/// floating-point geometry: the ball stays between the walls and never gets
/// inside a brick (its center stays at least R, minus a few units of rounding,
/// from every brick's outline).
@Suite struct CollisionInvariantTests {
    let physics = BallPhysics()

    /// Signed distance from a point to a convex polygon: negative inside.
    static func distance(_ px: Double, _ py: Double, polygon: [(Double, Double)]) -> Double {
        var inside = true
        var best = Double.infinity
        for i in polygon.indices {
            let (ax, ay) = polygon[i]
            let (bx, by) = polygon[(i + 1) % polygon.count]
            let (ex, ey) = (bx - ax, by - ay)
            let cross = ex * (py - ay) - ey * (px - ax)
            if cross < 0 { inside = false } // polygons are counterclockwise
            let t = max(0, min(1, ((px - ax) * ex + (py - ay) * ey) / (ex * ex + ey * ey)))
            let (cx, cy) = (ax + t * ex - px, ay + t * ey - py)
            best = min(best, (cx * cx + cy * cy).squareRoot())
        }
        return inside ? -best : best
    }

    /// Distance from a point to a segment.
    static func distance(_ px: Double, _ py: Double, segment a: (Double, Double), _ b: (Double, Double)) -> Double {
        let (ex, ey) = (b.0 - a.0, b.1 - a.1)
        let length = ex * ex + ey * ey
        let t = length == 0 ? 0 : max(0, min(1, ((px - a.0) * ex + (py - a.1) * ey) / length))
        let (cx, cy) = (a.0 + t * ex - px, a.1 + t * ey - py)
        return (cx * cx + cy * cy).squareRoot()
    }

    /// Whether two segments cross or touch. A point that is merely on the line
    /// through the other segment, outside the segment itself, doesn't count.
    static func segmentsIntersect(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ d: (Double, Double)) -> Bool {
        func side(_ p: (Double, Double), _ q: (Double, Double), _ r: (Double, Double)) -> Double {
            (q.0 - p.0) * (r.1 - p.1) - (q.1 - p.1) * (r.0 - p.0)
        }
        func within(_ p: (Double, Double), _ q: (Double, Double), _ r: (Double, Double)) -> Bool {
            r.0 >= min(p.0, q.0) && r.0 <= max(p.0, q.0) && r.1 >= min(p.1, q.1) && r.1 <= max(p.1, q.1)
        }
        let d1 = side(c, d, a), d2 = side(c, d, b), d3 = side(a, b, c), d4 = side(a, b, d)
        if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) { return true }
        return (d1 == 0 && within(c, d, a)) || (d2 == 0 && within(c, d, b))
            || (d3 == 0 && within(a, b, c)) || (d4 == 0 && within(a, b, d))
    }

    /// Smallest distance from the segment a-b to a convex polygon: negative or 0
    /// if the segment reaches inside it.
    static func distance(segment a: (Double, Double), _ b: (Double, Double), polygon: [(Double, Double)]) -> Double {
        let atEnds = min(distance(a.0, a.1, polygon: polygon), distance(b.0, b.1, polygon: polygon))
        if atEnds <= 0 { return atEnds }
        var best = atEnds
        for i in polygon.indices {
            let (v, w) = (polygon[i], polygon[(i + 1) % polygon.count])
            if segmentsIntersect(a, b, v, w) { return 0 }
            best = min(best, distance(v.0, v.1, segment: a, b))
        }
        return best
    }

    /// The nearest brick to the straight path from `a` to `b`, among bricks
    /// within a cell of it.
    static func closestBrick(from a: Vec2, to b: Vec2, on board: Board) -> (distance: Double, brick: CellPosition?) {
        let cell = board.unitsPerCell
        let columns = Int(min(a.x, b.x) / cell)...Int(max(a.x, b.x) / cell + 2)
        let rows = (board.rows - Int(max(a.y, b.y) / cell) - 1)...(board.rows - Int(min(a.y, b.y) / cell) + 1)
        var best = (distance: Double.infinity, brick: CellPosition?.none)
        for p in board.brickPositions where columns.contains(p.column) && rows.contains(p.row) {
            guard case .brick(let brick) = board[p] else { continue }
            let d = distance(segment: (Double(a.x), Double(a.y)), (Double(b.x), Double(b.y)),
                             polygon: outline(brick.kind, board.rect(of: p)))
            if d < best.distance { best = (d, p) }
        }
        return best
    }

    /// A brick's outline as a counterclockwise polygon.
    static func outline(_ kind: BrickKind, _ rect: Rect) -> [(Double, Double)] {
        let bl = (Double(rect.minX), Double(rect.minY)), br = (Double(rect.maxX), Double(rect.minY))
        let tr = (Double(rect.maxX), Double(rect.maxY)), tl = (Double(rect.minX), Double(rect.maxY))
        switch kind {
        case .plain, .bomb: return [bl, br, tr, tl]
        case .triangle(let o):
            switch o {
            case .bottomLeft: return [bl, br, tl]
            case .bottomRight: return [bl, br, tr]
            case .topLeft: return [bl, tr, tl]
            case .topRight: return [br, tr, tl]
            }
        }
    }

    static func randomBoard(_ rng: inout SeededGenerator) -> Board {
        var board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        let orientations = TriangleOrientation.allCases
        for row in 2...8 {
            for col in 1...9 {
                let health = rng.next(in: 1...30)
                switch rng.next(in: 0...9) {
                case 0...2: break
                case 3: board[row, col] = .ring
                case 4...6: board[row, col] = .brick(Brick(.plain, health: health))
                case 7, 8: board[row, col] = .brick(Brick(.triangle(orientations[rng.next(in: 0...3)]), health: health))
                default: board[row, col] = .brick(Brick(.bomb(.row), health: health))
                }
            }
        }
        return board
    }

    @Test func thePathCheckerMeasuresWhatItShould() {
        // r5c5 spans x 16384...20480, y 24576...28672.
        var board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        board[5, 5] = Make.plain(1)
        board[5, 6] = .brick(Brick(.triangle(.bottomLeft), health: 1)) // x 20480...24576
        // Straight through r5c5, both ends outside it: 0, not the end-point distance.
        let through = Self.closestBrick(from: Vec2(15000, 26000), to: Vec2(19000, 30000), on: board)
        #expect(through.distance <= 0 && through.brick == CellPosition(row: 5, column: 5))
        // Passing 300 under r5c5's bottom edge, end points far to the sides: 300.
        let under = Self.closestBrick(from: Vec2(14000, 24276), to: Vec2(19000, 24276), on: board)
        #expect(abs(under.distance - 300) < 0.001)
        // The triangle alone (bottom-left, r5c6: its slanted face runs from
        // (24576, 24576) up to its top-left corner (20480, 28672), so near the top
        // it is a thin sliver). A path at y 28600 whose ends are both outside it
        // cuts through that sliver: caught, though neither end is inside.
        var triangleOnly = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        triangleOnly[5, 6] = .brick(Brick(.triangle(.bottomLeft), health: 1))
        let tip = Self.closestBrick(from: Vec2(20300, 28600), to: Vec2(20800, 28600), on: triangleOnly)
        #expect(tip.distance <= 0 && tip.brick == CellPosition(row: 5, column: 6), "\(tip)")
        #expect(Self.distance(20300, 28600, polygon: Self.outline(.triangle(.bottomLeft), triangleOnly.rect(of: CellPosition(row: 5, column: 6)))) > 0)
        #expect(Self.distance(20800, 28600, polygon: Self.outline(.triangle(.bottomLeft), triangleOnly.rect(of: CellPosition(row: 5, column: 6)))) > 0)
        // 28 units above that corner: close, but outside.
        let clip = Self.closestBrick(from: Vec2(20300, 28700), to: Vec2(20800, 28700), on: triangleOnly)
        #expect(clip.distance > 27 && clip.distance < 29, "\(clip)")
        // A point exactly on the line through r5c5's left edge (x 16384), 1576
        // below the brick, is 1576 from it, not touching it.
        let onTheLine = Self.closestBrick(from: Vec2(16384, 23000), to: Vec2(16384, 23000), on: board)
        #expect(abs(onTheLine.distance - 1576) < 0.001, "\(onTheLine)")
        // Far from everything.
        #expect(Self.closestBrick(from: Vec2(1000, 1000), to: Vec2(2000, 1500), on: board).brick == nil)
    }

    @Test func randomBallsNeverEnterABrickAndAlwaysLand() {
        // 40 boards, 25 balls each, run one after another so bricks wear down.
        // Every fifth ball launches from the floor like a real shot; the rest
        // start in a random empty cell heading in a random direction, to reach
        // bricks from every side and angle.
        var rng = SeededGenerator(seed: 4_242)
        let r = Double(physics.constants.ballRadius)
        let slack = 8.0
        var faces = 0, diagonals = 0, corners = 0, ties = 0
        var ringsTaken = 0, bombsFired = 0
        var segmentsChecked = 0
        for boardNumber in 0..<40 {
            var board = Self.randomBoard(&rng)
            let ringsAtStart = board.positions.filter { board[$0] == .ring }.count
            var taken: [CellPosition] = []
            var fired: [CellPosition] = []
            for ballNumber in 0..<25 {
                var ball: Ball
                if ballNumber % 5 == 0 {
                    let aim = rng.next(in: physics.table.aimRange)
                    ball = physics.launchedBall(id: ballNumber, x: Int64(rng.next(in: 0...Int(board.width))),
                                                aimIndex: aim, board: board)
                } else {
                    let open = board.positions.filter { board[$0] == .empty || board[$0] == .ring }
                    let cell = board.rect(of: open[rng.next(in: 0...(open.count - 1))])
                    let direction = physics.table.applyingAntiStall(rng.next(in: 0...(physics.table.count - 1)),
                                                                    minimumSteps: physics.constants.minimumAngleSteps)
                    ball = Ball(id: ballNumber, position: Vec2((cell.minX + cell.maxX) / 2, (cell.minY + cell.maxY) / 2),
                                direction: direction)
                }
                let label = "board \(boardNumber) ball \(ballNumber)"
                var contacts: [Contact] = []
                var events: [BoardEvent] = []
                var tick = 0
                while ball.inPlay && tick < 300_000 {
                    // The ball's path through a tick is straight lines between
                    // its start, each contact and its end. Check every one of
                    // those segments, not just the points, against the bricks
                    // that existed at that moment: replay the tick's events in
                    // order, removing a brick when it breaks or is blasted.
                    var shadow = board
                    var from = ball.position
                    var log: [BallEvent] = []
                    physics.advance(&ball, tick: tick, board: &board, applyEffects: true, log: &log)
                    func check(_ a: Vec2, _ b: Vec2) {
                        for point in [a, b] {
                            let (px, py) = (Double(point.x), Double(point.y))
                            #expect(px >= r - slack && px <= Double(board.width) - r + slack, "\(label) tick \(tick)")
                            #expect(py >= r - slack && py <= Double(board.height) - r + slack, "\(label) tick \(tick)")
                        }
                        let d = Self.closestBrick(from: a, to: b, on: shadow)
                        #expect(d.distance >= r - slack, "\(label) tick \(tick): path \(a) to \(b) came \(d.distance) from \(d.brick)")
                        segmentsChecked += 1
                    }
                    for entry in log {
                        switch entry {
                        case .contact(let c):
                            check(from, c.position)
                            from = c.position
                            contacts.append(c)
                        case .board(let e):
                            switch e.kind {
                            case .broken(let gone), .blasted(let gone, _): shadow[gone] = .empty
                            default: break
                            }
                            events.append(e)
                        }
                    }
                    check(from, ball.position)
                    tick += 1
                }
                #expect(!ball.inPlay, "\(label) never landed")
                for e in events {
                    switch e.kind {
                    case .ringCollected(let p): taken.append(p)
                    case .bombFired(let p): fired.append(p)
                    default: break
                    }
                }
                for c in contacts {
                    if c.surfaces.count > 1 { ties += 1 }
                    for surface in c.surfaces {
                        switch surface {
                        case .brickFace(_, .diagonal): diagonals += 1
                        case .brickFace: faces += 1
                        case .brickCorner: corners += 1
                        default: break
                        }
                    }
                }
            }
            // Each ring is taken at most once, and every ring is either taken or still there.
            #expect(Set(taken).count == taken.count, "board \(boardNumber): a ring was taken twice")
            #expect(taken.count + board.positions.filter { board[$0] == .ring }.count == ringsAtStart, "board \(boardNumber)")
            #expect(Set(fired).count == fired.count, "board \(boardNumber): a bomb fired twice")
            ringsTaken += taken.count
            bombsFired += fired.count
        }
        print("CollisionInvariantTests path segments checked \(segmentsChecked)")
        #expect(segmentsChecked > 100_000)
        print("CollisionInvariantTests rings taken \(ringsTaken), bombs fired \(bombsFired)")
        #expect(ringsTaken > 100)
        #expect(bombsFired > 100)
        print("CollisionInvariantTests coverage: faces \(faces), diagonals \(diagonals), corners \(corners), same-moment contacts \(ties)")
        // Coverage floors, so the test can't quietly stop exercising what it checks.
        // The seed is fixed, so these are stable; measured: 11604, 2393, 1545, 144.
        #expect(faces > 10_000)
        #expect(diagonals > 2_000)
        #expect(corners > 1_000)
        #expect(ties > 100)
    }
}
