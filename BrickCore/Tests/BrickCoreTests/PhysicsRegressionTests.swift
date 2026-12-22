import Testing
@testable import BrickCore

/// The physics regression suite: the design doc's list of cases (each
/// triangle orientation, a seam hit, a simultaneous wall and brick contact, a
/// bomb chain, a ring touched in the last volley before it would reach the
/// warning row, and a near-horizontal ball), plus the regressions found while
/// building (the narrow V, pockets at any angle).
///
/// Board geometry, with the v1 constants: cells are 4096 units, the ball
/// radius R is 512, the board is 36864 wide and 45056 tall. Row r's bottom
/// edge is at (11 - r) * 4096; column c's left edge is at (c - 1) * 4096.
/// r5c5 spans x 16384...20480 and y 24576...28672, centered at (18432, 26624).
@Suite struct PhysicsRegressionTests {
    let physics = BallPhysics()
    let table = AimTable.standard
    let r: Int64 = 512
    let width: Int64 = 9 * 4096
    let height: Int64 = 11 * 4096
    let center = Vec2(18432, 26624)
    let pos = CellPosition(row: 5, column: 5)

    // Directions in the aim table (0.25 degree steps).
    let up = 360
    let down = 1080
    let upRight45 = 180
    let upLeft45 = 540

    func emptyBoard() -> Board { Board(rows: 11, columns: 9, unitsPerCell: 4096) }
    func cell(_ row: Int, _ column: Int) -> CellPosition { CellPosition(row: row, column: column) }
    func triangle(_ o: TriangleOrientation, _ health: Int = 5) -> Cell { .brick(Brick(.triangle(o), health: health)) }
    func bomb(_ shape: BlastShape, _ health: Int) -> Cell { .brick(Brick(.bomb(shape), health: health)) }

    func diagonalNormal(_ o: TriangleOrientation) -> Int {
        BrickGeometry.faces(.triangle(o), rect: emptyBoard().rect(of: pos), table: table).first { $0.face == .diagonal }!.normalIndex
    }

    /// Advances one ball until its first contact (or it lands), with board events.
    func untilFirstContact(_ ball: inout Ball, on board: inout Board, maxTicks: Int = 200) -> (contacts: [Contact], events: [BoardEvent]) {
        var contacts: [Contact] = []
        var events: [BoardEvent] = []
        for tick in 0..<maxTicks where ball.inPlay && contacts.isEmpty {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts, events: &events)
        }
        return (contacts, events)
    }

    /// Advances one ball for `ticks` ticks (or until it lands), with board events.
    func run(_ ball: inout Ball, on board: inout Board, ticks: Int) -> (contacts: [Contact], events: [BoardEvent]) {
        var contacts: [Contact] = []
        var events: [BoardEvent] = []
        for tick in 0..<ticks where ball.inPlay {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts, events: &events)
        }
        return (contacts, events)
    }

    // MARK: Each triangle orientation

    @Test func headOnIntoEachDiagonalReverses() {
        for o in TriangleOrientation.allCases {
            var board = emptyBoard()
            board[pos] = triangle(o)
            let normal = diagonalNormal(o)
            let n = table.direction(normal)
            let start = center + Vec2(n.x.signum() * 1536, n.y.signum() * 1536)
            var ball = Ball(id: 0, position: start, direction: table.wrap(normal + 720))
            let contact = untilFirstContact(&ball, on: &board).contacts.first
            #expect(contact?.surfaces == [.brickFace(pos, .diagonal)], "\(o)")
            #expect(contact?.brickHit == pos, "\(o)")
            #expect(ball.direction == normal, "\(o) should bounce straight back")
            #expect(board[pos] == triangle(o, 4), "\(o)")
            // Independent check: the contact is R from the slanted face (which runs through the center).
            if let c = contact?.position {
                let distance = abs(Double(n.x.signum()) * Double(c.x - center.x) + Double(n.y.signum()) * Double(c.y - center.y)) / 2.0.squareRoot()
                #expect(abs(distance - 512) <= 3, "\(o): \(distance)")
            }
        }
    }

    @Test func aVerticalBallOffADiagonalGoesNearlyFlatThenAntiStallTurnsItDown() {
        // A steep ball turned exactly horizontal by a triangle. The anti-stall
        // rule turns it 2 degrees downward, keeping left or right.
        let cases: [(TriangleOrientation, fromAbove: Bool, expected: Int)] = [
            (.bottomLeft, true, 1440 - 8),  // down -> right -> down-right
            (.bottomRight, true, 720 + 8),  // down -> left -> down-left
            (.topLeft, false, 1440 - 8),    // up -> right -> down-right
            (.topRight, false, 720 + 8),    // up -> left -> down-left
        ]
        for (o, fromAbove, expected) in cases {
            var board = emptyBoard()
            board[pos] = triangle(o)
            var ball = Ball(id: 0, position: center + Vec2(0, fromAbove ? 1536 : -1536), direction: fromAbove ? down : up)
            let contact = untilFirstContact(&ball, on: &board).contacts.first
            #expect(contact?.surfaces == [.brickFace(pos, .diagonal)], "\(o)")
            #expect(ball.direction == expected, "\(o)")
        }
    }

    // MARK: Seam hits

    @Test func horizontalSeamActsAsOneWallAndDamagesOnlyTheLowerColumn() {
        // Straight up into the seam between r5c3 and r5c4.
        var board = emptyBoard()
        let left = cell(5, 3)
        let right = cell(5, 4)
        board[left] = Make.plain(5)
        board[right] = Make.plain(5)
        var ball = Ball(id: 0, position: Vec2(3 * 4096, 24576 - r - 512), direction: up)
        let contacts = untilFirstContact(&ball, on: &board).contacts
        #expect(contacts.count == 1)
        #expect(contacts.first?.surfaces == [.brickFace(left, .bottom), .brickFace(right, .bottom)])
        #expect(contacts.first?.brickHit == left)
        #expect(ball.direction == down) // one reflection, not two
        #expect(board[left] == Make.plain(4))
        #expect(board[right] == Make.plain(5))
    }

    @Test func verticalSeamDamagesOnlyTheLowerRow() {
        // From the right, up-left into the seam between r4c5 (above) and r5c5 (below).
        var board = emptyBoard()
        let upper = cell(4, 5)
        let lower = cell(5, 5)
        board[upper] = Make.plain(5)
        board[lower] = Make.plain(5)
        let faceX: Int64 = 20480 + r
        let seamY: Int64 = 28672
        var ball = Ball(id: 0, position: Vec2(faceX + 724, seamY - 724), direction: upLeft45)
        let contacts = untilFirstContact(&ball, on: &board).contacts
        #expect(contacts.count == 1)
        #expect(contacts.first?.position == Vec2(faceX, seamY))
        #expect(contacts.first?.brickHit == lower)
        #expect(ball.direction == upRight45)
        #expect(board[upper] == Make.plain(5))
        #expect(board[lower] == Make.plain(4))
    }

    @Test func diagonalSeamActsAsOneWall() {
        // Two bottom-left triangles whose diagonals line up (r5c5 and r6c6),
        // hit exactly where they meet: one reflection, the lower row damaged.
        var board = emptyBoard()
        let lower = cell(6, 6)
        board[pos] = triangle(.bottomLeft)
        board[lower] = triangle(.bottomLeft)
        let meet = Vec2(20480, 24576)
        var ball = Ball(id: 0, position: meet + Vec2(1536, 1536), direction: 900)
        let contact = untilFirstContact(&ball, on: &board).contacts.first
        #expect(contact?.surfaces == [.brickFace(pos, .diagonal), .brickFace(lower, .diagonal)])
        #expect(contact?.brickHit == lower)
        #expect(ball.direction == 180)
        #expect(board[pos] == triangle(.bottomLeft, 5))
        #expect(board[lower] == triangle(.bottomLeft, 4))
    }

    // MARK: Simultaneous contacts (pockets)

    @Test func wallAndBrickAtTheSameMoment() {
        // r5c9 touches the right wall. Up-right at 45 degrees into the pocket
        // between the wall and the brick's bottom face, reaching both at once.
        var board = emptyBoard()
        let brick = cell(5, 9)
        board[brick] = Make.plain(5)
        let wallX = width - r
        let faceY: Int64 = 24576 - r
        var ball = Ball(id: 0, position: Vec2(wallX - 2 * 724, faceY - 2 * 724), direction: upRight45)
        let contact = untilFirstContact(&ball, on: &board).contacts.first
        #expect(contact?.surfaces == [.rightWall, .brickFace(brick, .bottom)])
        #expect(contact?.position == Vec2(wallX, faceY))
        #expect(contact?.brickHit == brick)
        #expect(ball.direction == 900) // a pocket: the ball reverses, straight back
        #expect(board[brick] == Make.plain(4))
    }

    @Test func aPocketAtAnyAngleSendsTheBallStraightBack() {
        // At 10 degrees into the top-right corner: both walls at once, facing
        // different directions, so the ball reverses to 190 degrees (index 760).
        // Design doc v10, Oct 22 update. (The earlier "sum the normals" rule
        // gave 260 degrees.)
        var board = emptyBoard()
        let v = table.direction(40)
        var ball = Ball(id: 0, position: Vec2(width - r - 3 * v.x, height - r - 3 * v.y), direction: 40)
        let contact = untilFirstContact(&ball, on: &board).contacts.first
        #expect(contact?.surfaces == [.rightWall, .topWall])
        #expect(ball.direction == 760)
    }

    @Test func aBallInANarrowVNeverSlipsIntoTheTriangle() {
        // Found by the random stress test. r7c7 is a top-left triangle (slanted
        // face looking down-right) sitting on r8c7. A ball coming in at 205
        // degrees hits the slanted face, then the flat top of r8c7 two subticks
        // later, and heads back up-left. It sat 1 unit past the slanted face's
        // line, which used to count as "behind" it, so it went straight in.
        var board = emptyBoard()
        let tri = cell(7, 7)
        board[tri] = triangle(.topLeft, 1_000)
        board[8, 7] = Make.plain(1_000)
        var ball = Ball(id: 0, position: Vec2(28987, 18395), direction: 821)
        var contacts: [Contact] = []
        let outline = CollisionInvariantTests.outline(.triangle(.topLeft), board.rect(of: tri))
        for tick in 0..<12 {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts)
            let d = CollisionInvariantTests.distance(Double(ball.position.x), Double(ball.position.y), polygon: outline)
            #expect(d >= 504, "tick \(tick): \(d) from the triangle")
        }
        #expect(contacts.filter { $0.surfaces.contains(.brickFace(tri, .diagonal)) }.count >= 2)
    }

    // MARK: Bomb chains

    @Test func aBombCaughtInABlastFiresWhateverItsHealth() {
        // A row bomb catches a column bomb with 50 health.
        var board = emptyBoard()
        board[cell(5, 2)] = bomb(.row, 1)
        board[cell(5, 7)] = bomb(.column, 50)
        board[cell(2, 7)] = Make.plain(3)
        board[cell(9, 7)] = Make.plain(3)
        board[cell(9, 8)] = Make.plain(3) // not in either blast
        let happened = board.hit(cell(5, 2), damage: 1)
        #expect(happened == [
            .broken(cell(5, 2)),
            .bombFired(cell(5, 2)),
            .blasted(cell(5, 7), byBomb: cell(5, 2)),
            .bombFired(cell(5, 7)),
            .blasted(cell(2, 7), byBomb: cell(5, 7)),
            .blasted(cell(9, 7), byBomb: cell(5, 7)),
        ])
        #expect(board.brickPositions == [cell(9, 8)])
    }

    @Test func aBombHitFiresAndTheChainIsResolvedBeforeTheBallMovesOn() {
        // Straight up into a row bomb at r5c5 with 1 health. Its blast removes
        // r5c1; the ball bounces off the bomb and lands. Events come in order,
        // all at the contact's moment.
        var board = emptyBoard()
        board[5, 5] = bomb(.row, 1)
        board[5, 1] = Make.plain(9)
        var ball = Ball(id: 2, position: Vec2(18432, 24576 - 512 - 512), direction: up)
        let (contacts, events) = run(&ball, on: &board, ticks: 60)
        #expect(contacts.first?.brickHit == cell(5, 5))
        #expect(events.map(\.kind) == [
            .broken(cell(5, 5)),
            .bombFired(cell(5, 5)),
            .blasted(cell(5, 1), byBomb: cell(5, 5)),
        ])
        #expect(events.allSatisfy { $0.tick == 0 && $0.subtick == 512 && $0.ballID == 2 })
        #expect(!board.hasBricks)
        #expect(!ball.inPlay)
    }

    // MARK: A ring in the last volley before the warning row

    @Test func aRingTouchedInTheLastVolleyBeforeTheWarningRowStillCounts() {
        // A ring in row 10, on the path, is taken during the volley and counts;
        // an untouched ring beside it reaches the warning row and is removed
        // with no effect.
        let starting = Array(repeating: Make.emptyLine, count: 8) + [Make.line([1: .ring, 5: .ring])]
        var play = StagePlay(layout: Layout(startingLines: starting, lineSequence: [Make.emptyLine]))
        play.launch(aimIndex: up)
        play.finishVolley()
        #expect(play.lastResolution?.ringsCollected == 1)
        #expect(play.lastResolution?.ringsLostAtWarningRow == [cell(11, 1)])
        #expect(play.volleySize == 101)
        #expect(play.board[11, 1] == .empty)
        #expect(play.phase == .aiming)
    }

    // MARK: A near-horizontal ball

    @Test func aBallAtTheMinimumAngleCrossesBricksAndLands() {
        var board = emptyBoard()
        for c in [2, 4, 6, 8] { board[10, c] = Make.plain(2) }
        var ball = physics.launchedBall(id: 0, x: 600, aimIndex: 1, board: board)
        #expect(ball.direction == 8)
        var contacts: [Contact] = []
        var tick = 0
        while ball.inPlay && tick < 100_000 {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts)
            tick += 1
        }
        #expect(!ball.inPlay)
        #expect(contacts.contains { $0.brickHit != nil })
    }
}
