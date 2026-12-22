import Testing
@testable import BrickCore

/// Damage, bombs and chains, rings.
@Suite struct BombTests {
    func pos(_ r: Int, _ c: Int) -> CellPosition { CellPosition(row: r, column: c) }
    func bomb(_ shape: BlastShape, _ health: Int) -> Cell { .brick(Brick(.bomb(shape), health: health)) }
    func emptyBoard() -> Board { Board(rows: 11, columns: 9, unitsPerCell: 4096) }

    @Test func aHitDamagesAndABrickBreaksAtZero() {
        var board = emptyBoard()
        board[pos(5, 5)] = Make.plain(2)
        #expect(board.hit(pos(5, 5), damage: 1) == [.damaged(pos(5, 5), healthLeft: 1)])
        #expect(board[pos(5, 5)] == Make.plain(1))
        #expect(board.hit(pos(5, 5), damage: 1) == [.broken(pos(5, 5))])
        #expect(board[pos(5, 5)] == .empty)
    }

    @Test func aBombOnlyFiresWhenItsHealthReachesZero() {
        var board = emptyBoard()
        board[pos(5, 5)] = bomb(.row, 2)
        board[pos(5, 1)] = Make.plain(9)
        #expect(board.hit(pos(5, 5), damage: 1) == [.damaged(pos(5, 5), healthLeft: 1)])
        #expect(board[pos(5, 1)] == Make.plain(9))
    }

    @Test func aRowBlastRemovesBricksOutrightButNotRings() {
        var board = emptyBoard()
        board[pos(5, 5)] = bomb(.row, 1)
        board[pos(5, 1)] = Make.plain(99)
        board[pos(5, 3)] = .brick(Brick(.triangle(.topLeft), health: 99))
        board[pos(5, 7)] = .ring
        board[pos(5, 9)] = Make.plain(1)
        board[pos(4, 5)] = Make.plain(5) // outside the row: untouched
        let happened = board.hit(pos(5, 5), damage: 1)
        #expect(happened == [
            .broken(pos(5, 5)),
            .bombFired(pos(5, 5)),
            .blasted(pos(5, 1), byBomb: pos(5, 5)),
            .blasted(pos(5, 3), byBomb: pos(5, 5)),
            .blasted(pos(5, 9), byBomb: pos(5, 5)),
        ])
        #expect(board[pos(5, 7)] == .ring)
        #expect(board[pos(4, 5)] == Make.plain(5))
        #expect(board.brickPositions == [pos(4, 5)])
    }


    @Test func eachBombFiresOnceEvenWhenBombsCatchEachOther() {
        // Two row bombs in the same row: each is in the other's blast.
        var board = emptyBoard()
        board[pos(6, 3)] = bomb(.row, 1)
        board[pos(6, 6)] = bomb(.row, 7)
        let happened = board.hit(pos(6, 3), damage: 1)
        #expect(happened == [
            .broken(pos(6, 3)),
            .bombFired(pos(6, 3)),
            .blasted(pos(6, 6), byBomb: pos(6, 3)),
            .bombFired(pos(6, 6)),
        ])
        #expect(happened.filter { if case .bombFired = $0 { true } else { false } }.count == 2)
    }

    @Test func chainsFireInTheOrderBombsWereCaught() {
        // A cross bomb catches B (left, same row) and C (below, same column).
        // Reading order puts B (row 5) before C (row 7), so B fires first, and
        // D, caught by B, fires after C.
        var board = emptyBoard()
        let a = pos(5, 5), b = pos(5, 2), c = pos(7, 5), d = pos(2, 2)
        board[a] = bomb(.cross, 1)
        board[b] = bomb(.column, 9)
        board[c] = bomb(.square3x3, 9)
        board[d] = bomb(.row, 9)
        let fired = board.hit(a, damage: 1).compactMap { kind -> CellPosition? in
            if case .bombFired(let p) = kind { p } else { nil }
        }
        #expect(fired == [a, b, c, d])
    }

    @Test func squareBlastHitsItsEightNeighbors() {
        var board = emptyBoard()
        board[pos(5, 5)] = bomb(.square3x3, 1)
        for (r, c) in [(4, 4), (4, 6), (6, 4), (6, 6), (5, 6), (3, 5)] { board[pos(r, c)] = Make.plain(9) }
        _ = board.hit(pos(5, 5), damage: 1)
        #expect(board.brickPositions == [pos(3, 5)])
    }
}

/// Bombs and rings through the physics: geometry as in BallPhysicsTests (cells
/// 4096 units, R = 512, ring radius 1024, r5c5 centered at (18432, 26624)).
@Suite struct BombRingPhysicsTests {
    let physics = BallPhysics()
    let center = Vec2(18432, 26624)
    let ring = CellPosition(row: 5, column: 5)
    func emptyBoard() -> Board { Board(rows: 11, columns: 9, unitsPerCell: 4096) }

    func run(_ ball: inout Ball, _ board: inout Board, ticks: Int, effects: Bool = true) -> (contacts: [Contact], events: [BoardEvent]) {
        var contacts: [Contact] = []
        var events: [BoardEvent] = []
        for tick in 0..<ticks where ball.inPlay {
            physics.advance(&ball, tick: tick, board: &board, applyEffects: effects, contacts: &contacts, events: &events)
        }
        return (contacts, events)
    }

    @Test func aRingIsTakenWithoutChangingThePath() {
        var withRing = emptyBoard()
        withRing[ring] = .ring
        var empty = emptyBoard()
        // Straight up, centers 1536 (R + ring radius) apart after 512 subticks.
        let start = Vec2(18432, 26624 - 1536 - 512)
        var a = Ball(id: 4, position: start, direction: 360)
        var b = Ball(id: 4, position: start, direction: 360)
        let (contacts, events) = run(&a, &withRing, ticks: 3)
        _ = run(&b, &empty, ticks: 3)
        #expect(events == [BoardEvent(tick: 0, subtick: 512, ballID: 4, kind: .ringCollected(ring))])
        #expect(contacts.isEmpty)
        #expect(a == b)
        #expect(withRing[ring] == .empty)
    }

    @Test func onlyTheFirstBallToTouchARingTakesIt() {
        var board = emptyBoard()
        board[ring] = .ring
        var first = Ball(id: 0, position: Vec2(18432, 20000), direction: 360)
        var second = Ball(id: 1, position: Vec2(18432, 20000), direction: 360)
        let one = run(&first, &board, ticks: 10).events
        let two = run(&second, &board, ticks: 10).events
        #expect(one.map(\.kind) == [.ringCollected(ring)])
        #expect(two.isEmpty)
    }

    @Test func ringTouchIsDecidedByTheCirclesMeeting() {
        // Passing straight up with the centers 1536 apart at closest: touches.
        // 1537 apart: misses.
        for (offset, touches) in [(Int64(1535), true), (1536, true), (1537, false)] {
            var board = emptyBoard()
            board[ring] = .ring
            var ball = Ball(id: 0, position: Vec2(center.x - offset, 18000), direction: 360)
            let events = run(&ball, &board, ticks: 15).events
            #expect(events.isEmpty != touches, "offset \(offset)")
        }
    }

    @Test func aBallAlreadyOverlappingARingTakesItWhicheverWayItMoves() {
        var board = emptyBoard()
        board[ring] = .ring
        var ball = Ball(id: 0, position: center + Vec2(1000, 0), direction: 0) // moving away
        let events = run(&ball, &board, ticks: 1).events
        #expect(events == [BoardEvent(tick: 0, subtick: 0, ballID: 0, kind: .ringCollected(ring))])
    }

    @Test func severalRingsInOneStretchAreTakenInTimeOrder() {
        var board = emptyBoard()
        let low = CellPosition(row: 8, column: 5), high = CellPosition(row: 6, column: 5)
        board[low] = .ring
        board[high] = .ring
        var ball = Ball(id: 0, position: Vec2(18432, 600), direction: 360)
        let events = run(&ball, &board, ticks: 40).events
        #expect(events.map(\.kind) == [.ringCollected(low), .ringCollected(high)])
        #expect(events[0].tick < events[1].tick)
    }

    @Test func twoRingsInOneTickAreTakenInTimeOrder() {
        // Starting exactly at the reach of r6c5's ring (taken at once), then
        // reaching r5c5's ring at the very end of the same tick.
        var board = emptyBoard()
        let lower = CellPosition(row: 6, column: 5), upper = CellPosition(row: 5, column: 5)
        board[lower] = .ring
        board[upper] = .ring
        var ball = Ball(id: 0, position: Vec2(18432, 22528 + 1536), direction: 360)
        let events = run(&ball, &board, ticks: 1).events
        #expect(events == [
            BoardEvent(tick: 0, subtick: 0, ballID: 0, kind: .ringCollected(lower)),
            BoardEvent(tick: 0, subtick: 1024, ballID: 0, kind: .ringCollected(upper)),
        ])
    }

    @Test func thePreviewIgnoresRingsAndLeavesThemInPlace() {
        var board = emptyBoard()
        board[ring] = .ring
        let p = physics.preview(aimIndex: 360, launchX: 18432, board: board)
        #expect(p.points == [Vec2(18432, 512), Vec2(18432, 45056 - 512), Vec2(18432, 512)])
        #expect(board[ring] == .ring)
    }


    @Test func aBrickBlastedAwayNoLongerStopsTheNextBall() {
        // Ball 0 sets off a column bomb that removes r3c5; ball 1, on a path
        // that would have hit r3c5, goes through to the top wall.
        var board = emptyBoard()
        board[7, 3] = .brick(Brick(.bomb(.row), health: 1))
        board[7, 5] = .brick(Brick(.bomb(.column), health: 40))
        board[3, 5] = Make.plain(40)
        var first = Ball(id: 0, position: Vec2(10240, 16384 - 1024), direction: 360)
        var second = Ball(id: 1, position: Vec2(18432, 4000), direction: 360)
        _ = run(&first, &board, ticks: 5)
        #expect(board[3, 5] == .empty)
        let contacts = run(&second, &board, ticks: 60).contacts
        #expect(contacts.first?.surfaces == [.topWall])
    }
}
