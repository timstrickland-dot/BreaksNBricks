import Testing
@testable import BrickCore

/// Board geometry used below, with the v1 constants: cells are 4096 units, the
/// ball radius R is 512, the board is 36864 wide and 45056 tall. Row r's bottom
/// edge is at (11 - r) * 4096; column c's left edge is at (c - 1) * 4096.
@Suite struct BallPhysicsTests {
    let physics = BallPhysics()
    let r: Int64 = 512
    let width: Int64 = 9 * 4096
    let height: Int64 = 11 * 4096

    // Directions in the aim table (0.25 degree steps).
    let up = 360
    let down = 1080
    let upRight45 = 180   // (724, 724)
    let upLeft45 = 540    // (-724, 724)
    let downLeft45 = 900  // (-724, -724)

    func emptyBoard() -> Board { Board(rows: 11, columns: 9, unitsPerCell: 4096) }

    /// Advances one ball tick by tick until it has made `count` contacts or landed.
    func run(_ ball: inout Ball, on board: inout Board, contacts count: Int = 1, maxTicks: Int = 100) -> [Contact] {
        var contacts: [Contact] = []
        for tick in 0..<maxTicks where ball.inPlay && contacts.count < count {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts)
        }
        return contacts
    }

    // MARK: Free flight and walls

    @Test func freeFlightMovesOneVelocityPerTick() {
        var board = emptyBoard()
        var ball = Ball(id: 0, position: Vec2(18432, 10000), direction: up)
        var contacts: [Contact] = []
        physics.advance(&ball, tick: 0, board: &board, applyEffects: true, contacts: &contacts)
        #expect(ball.position == Vec2(18432, 11024))
        #expect(contacts.isEmpty)
    }

    @Test func bouncesOffTheTopWallMidTick() {
        var board = emptyBoard()
        let wallY = height - r
        var ball = Ball(id: 0, position: Vec2(18432, wallY - 512), direction: up)
        var contacts: [Contact] = []
        physics.advance(&ball, tick: 0, board: &board, applyEffects: true, contacts: &contacts)
        #expect(contacts == [Contact(tick: 0, subtick: 512, ballID: 0, position: Vec2(18432, wallY),
                                     surfaces: [.topWall], brickHit: nil)])
        #expect(ball.direction == down)
        #expect(ball.position == Vec2(18432, wallY - 512)) // the rest of the tick, going down
    }

    @Test func bouncesOffASideWall() {
        var board = emptyBoard()
        let wallX = width - r
        var ball = Ball(id: 0, position: Vec2(wallX - 724, 20000), direction: upRight45)
        let contacts = run(&ball, on: &board)
        #expect(contacts.first?.surfaces == [.rightWall])
        #expect(contacts.first?.position == Vec2(wallX, 20724))
        #expect(ball.direction == upLeft45)
    }

    @Test func hittingTwoWallsAtOnceCombinesIntoOneReflection() {
        // Heading exactly into the top-right corner: both walls in the same subtick.
        var board = emptyBoard()
        var ball = Ball(id: 0, position: Vec2(width - r - 2048, height - r - 2048), direction: upRight45)
        let contacts = run(&ball, on: &board)
        #expect(contacts.count == 1)
        #expect(contacts.first?.surfaces == [.rightWall, .topWall])
        #expect(contacts.first?.position == Vec2(width - r, height - r))
        #expect(ball.direction == downLeft45)
    }

    @Test func landingOnTheFloorTakesTheBallOutOfPlay() {
        var board = emptyBoard()
        var ball = Ball(id: 3, position: Vec2(18432, r + 512), direction: down)
        let contacts = run(&ball, on: &board)
        #expect(!ball.inPlay)
        #expect(ball.position == Vec2(18432, r))
        #expect(contacts == [Contact(tick: 0, subtick: 512, ballID: 3, position: Vec2(18432, r),
                                     surfaces: [.floor], brickHit: nil)])
    }

    @Test func launchIsClampedBetweenTheWallsAndUsesTheAntiStallRule() {
        let board = emptyBoard()
        #expect(physics.launchedBall(id: 0, x: 0, aimIndex: up, board: board).position == Vec2(r, r))
        #expect(physics.launchedBall(id: 0, x: width, aimIndex: up, board: board).position == Vec2(width - r, r))
        #expect(physics.launchedBall(id: 0, x: 18432, aimIndex: 1, board: board).direction == 8)
        #expect(physics.launchedBall(id: 0, x: 18432, aimIndex: 719, board: board).direction == 712)
        #expect(physics.launchedBall(id: 0, x: 18432, aimIndex: 0, board: board).direction == 8)
        #expect(physics.launchedBall(id: 0, x: 18432, aimIndex: 720, board: board).direction == 712)
    }

    // MARK: Square bricks

    @Test func bottomFaceHitDamagesAndBouncesAndABrokenBrickNoLongerDeflects() {
        var board = emptyBoard()
        let brick = CellPosition(row: 5, column: 5) // x 16384...20480, bottom edge y 24576
        board[brick] = Make.plain(2)
        let faceY: Int64 = 24576 - r

        var first = Ball(id: 0, position: Vec2(18432, faceY - 512), direction: up)
        let contacts = run(&first, on: &board)
        #expect(contacts.first?.surfaces == [.brickFace(brick, .bottom)])
        #expect(contacts.first?.brickHit == brick)
        #expect(contacts.first?.position == Vec2(18432, faceY))
        #expect(first.direction == down)
        #expect(board[brick] == Make.plain(1))

        var second = Ball(id: 1, position: Vec2(18432, faceY - 512), direction: up)
        _ = run(&second, on: &board)
        #expect(board[brick] == .empty)

        var third = Ball(id: 2, position: Vec2(18432, faceY - 512), direction: up)
        let after = run(&third, on: &board)
        #expect(after.first?.surfaces == [.topWall])
    }

    @Test func sideFaceHit() {
        var board = emptyBoard()
        let brick = CellPosition(row: 5, column: 5) // left edge x 16384, y 24576...28672
        board[brick] = Make.plain(5)
        let faceX: Int64 = 16384 - r
        var ball = Ball(id: 0, position: Vec2(faceX - 724, 25000), direction: upRight45)
        let contacts = run(&ball, on: &board)
        #expect(contacts.first?.surfaces == [.brickFace(brick, .left)])
        #expect(contacts.first?.position == Vec2(faceX, 25724))
        #expect(ball.direction == upLeft45)
        #expect(board[brick] == Make.plain(4))
    }



    @Test func tieBreakPrefersTheLowerRowThenTheLowerColumn() {
        func pos(_ r: Int, _ c: Int) -> CellPosition { CellPosition(row: r, column: c) }
        #expect(BallPhysics.brickToDamage(among: [pos(4, 3), pos(5, 3)]) == pos(5, 3))
        #expect(BallPhysics.brickToDamage(among: [pos(5, 4), pos(5, 3)]) == pos(5, 3))
        #expect(BallPhysics.brickToDamage(among: [pos(4, 1), pos(5, 9)]) == pos(5, 9))
        #expect(BallPhysics.brickToDamage(among: []) == nil)
    }

    @Test func facesCoveredByANeighborBrickAreNotSurfaces() {
        // r5c4 and r5c5 side by side: the faces between them are covered. A probe
        // inside r5c5, moving left toward r5c4's right face (x 16896), must pass
        // it and reach the left wall. (A ball can't get there in play; this
        // checks the covered face is really gone, which matters once corners
        // exist at seams.)
        var board = emptyBoard()
        board[5, 4] = Make.plain(1)
        board[5, 5] = Make.plain(1)
        let hits = physics.earliestHits(from: Vec2(17500, 26624), velocity: Vec2(-1024, 0), within: 1_000_000, board: board)
        #expect(hits.map(\.surface) == [.leftWall])
    }

    // MARK: Invariants

    @Test func randomShotsOnAnEmptyBoardStayInsideAndAlwaysLand() {
        // 200 seeded random aims and launch points. Every tick the ball stays
        // between the walls, and every shot reaches the floor (the anti-stall rule).
        var rng = SeededGenerator(seed: 2026_10_21)
        for _ in 0..<200 {
            var board = emptyBoard()
            let aim = rng.next(in: physics.table.aimRange)
            let x = Int64(rng.next(in: 0...Int(width)))
            var ball = physics.launchedBall(id: 0, x: x, aimIndex: aim, board: board)
            var contacts: [Contact] = []
            var tick = 0
            while ball.inPlay && tick < 50_000 {
                physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts)
                #expect(ball.position.x >= r && ball.position.x <= width - r, "aim \(aim), tick \(tick)")
                #expect(ball.position.y >= r && ball.position.y <= height - r, "aim \(aim), tick \(tick)")
                tick += 1
            }
            #expect(!ball.inPlay, "aim \(aim) never landed")
        }
    }
}

@Suite struct AimPreviewTests {
    let physics = BallPhysics()

    func boardWithToughBricks() -> Board {
        // Bricks too tough to break, so the real shot and the preview see the same board.
        var board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        for (row, col) in [(3, 2), (3, 3), (4, 7), (6, 5), (7, 1), (8, 8)] {
            board[row, col] = Make.plain(1_000_000)
        }
        for (row, col, o) in [(2, 5, TriangleOrientation.topLeft), (5, 2, .bottomRight), (6, 8, .topRight), (8, 4, .bottomLeft)] {
            board[row, col] = .brick(Brick(.triangle(o), health: 1_000_000))
        }
        // Rings never bend the path, so the real shot (which takes them) and the
        // preview (which doesn't) still agree.
        for (row, col) in [(4, 2), (5, 5), (6, 3), (9, 6), (9, 2), (2, 8)] {
            board[row, col] = .ring
        }
        return board
    }

    @Test func straightUpOnAnEmptyBoard() {
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        let p = physics.preview(aimIndex: 360, launchX: 18432, board: board)
        #expect(p.points == [Vec2(18432, 512), Vec2(18432, 45056 - 512), Vec2(18432, 512)])
        #expect(p.end == .floor)
        #expect(p.launchDirection == 360)
    }

    @Test func showsTheAntiStallAdjustment() {
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        #expect(physics.preview(aimIndex: 3, launchX: 18432, board: board).launchDirection == 8)
    }

    @Test func exactlyHorizontalAimLaunchesUpwardAtTheMinimumAngle() {
        // Design doc v10 (Oct 21 update): exactly horizontal resolves upward at
        // launch, keeping left or right. The ball leaves the floor and rises.
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        for (aim, expected) in [(0, 8), (720, 720 - 8)] {
            let p = physics.preview(aimIndex: aim, launchX: 18432, board: board, maxTicks: 50_000)
            #expect(p.launchDirection == expected)
            #expect(p.end == .floor)
            #expect(p.points.count > 2, "aim \(aim) should bounce before landing")
            #expect(p.points[1].y > p.points[0].y, "aim \(aim) should rise first")
        }
    }

    @Test func doesNotChangeTheBoard() {
        let board = boardWithToughBricks()
        let before = board
        _ = physics.preview(aimIndex: 300, launchX: 10000, board: board)
        #expect(board == before)
    }

    @Test func matchesTheRealShotExactly() {
        // The preview's points are the real ball's contact positions, for many aims.
        for aim in stride(from: 10, through: 710, by: 35) {
            let p = physics.preview(aimIndex: aim, launchX: 18432, board: boardWithToughBricks(), maxTicks: 3000)

            var board = boardWithToughBricks()
            var ball = physics.launchedBall(id: 0, x: 18432, aimIndex: aim, board: board)
            var contacts: [Contact] = []
            for tick in 0..<3000 where ball.inPlay {
                physics.advance(&ball, tick: tick, board: &board, applyEffects: true, contacts: &contacts)
            }
            var real = [physics.launchedBall(id: 0, x: 18432, aimIndex: aim, board: board).position]
            real += contacts.map(\.position)
            if ball.inPlay { real.append(ball.position) }

            #expect(p.points == real, "aim \(aim)")
            #expect(p.end == (ball.inPlay ? .tickLimit : .floor), "aim \(aim)")
        }
    }

    @Test func cutAtTheFirstBrickItKeepsTheWallBouncesOnTheWay() {
        // Up-right off the right wall, then into a brick: the cut preview is the
        // full preview's start, the wall bounce and the brick, nothing after.
        var board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        board[4, 7] = Make.plain(1_000_000) // on the path after the right-wall bounce
        let launchX: Int64 = 30_000
        let full = physics.preview(aimIndex: 250, launchX: launchX, board: board)
        let cut = physics.preview(aimIndex: 250, launchX: launchX, board: board, length: .toFirstBrick)
        #expect(cut.end == .firstBrick)
        #expect(cut.points.count == 3, "\(cut.points)")
        #expect(Array(full.points.prefix(cut.points.count)) == cut.points)
        #expect(full.points.count > cut.points.count)
    }

    @Test func cutAtTheFirstBrickOnAnEmptyBoardIsTheWholePath() {
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        let cut = physics.preview(aimIndex: 300, launchX: 18432, board: board, length: .toFirstBrick)
        #expect(cut == physics.preview(aimIndex: 300, launchX: 18432, board: board))
        #expect(cut.end == .floor)
    }

    @Test func endsAtTheTickLimitWhenTheBallNeverLands() {
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        let p = physics.preview(aimIndex: 360, launchX: 18432, board: board, maxTicks: 5)
        #expect(p.end == .tickLimit)
        #expect(p.points.last == Vec2(18432, 512 + 5 * 1024))
    }
}
