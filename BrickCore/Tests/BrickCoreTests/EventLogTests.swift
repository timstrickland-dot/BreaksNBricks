import Testing
@testable import BrickCore

/// The play's event log, and fast-forward equivalence.
@Suite struct EventLogTests {
    let up = 360
    let center: Int64 = 18432
    let empty = Make.emptyLine

    func contacts(_ log: [GameEvent]) -> [Contact] {
        log.compactMap { if case .ball(.contact(let c)) = $0 { c } else { nil } }
    }

    @Test func aTurnOnAnEmptyBoardIsLoggedInFull() throws {
        var play = StagePlay(layout: Layout(startingLines: [], lineSequence: [empty]))
        play.launch(aimIndex: up)
        play.finishVolley()
        let log = play.log
        #expect(log.first == .volleyStarted(turn: 1, aimIndex: up, direction: up, launchX: center, volleySize: 100))
        let launches = log.compactMap { if case .ballLaunched(let tick, let id) = $0 { (tick, id) } else { nil } }
        #expect(launches.map(\.0) == Array(stride(from: 0, through: 198, by: 2)))
        #expect(launches.map(\.1) == Array(0..<100))
        // Each ball: the top wall, then the floor.
        let c = contacts(log)
        #expect(c.count == 200)
        for id in 0..<100 {
            #expect(c.filter { $0.ballID == id }.map(\.surfaces) == [[.topWall], [.floor]], "ball \(id)")
        }
        let last = try #require(log.last)
        guard case .turnResolved(let turn, let ticks, let resolution) = last else {
            Issue.record("the log should end with the turn's resolution, not \(last)")
            return
        }
        #expect(turn == 1 && ticks == 284 && resolution == play.lastResolution)
    }

    @Test func eachBallsEventsComeInTheOrderTheyHappened() {
        // Straight up from the center: a ring in r7c5 is taken on the way, then
        // the ball hits a 1-health row bomb in r4c5, which fires and blasts r4c1.
        let ringLine = Make.line([5: .ring])
        let bombLine = Make.line([1: Make.plain(9), 5: .brick(Brick(.bomb(.row), health: 1))])
        let l = Layout(startingLines: [empty, empty, bombLine, empty, empty, ringLine], lineSequence: [empty])
        var play = StagePlay(layout: l)
        play.launch(aimIndex: up)
        play.advance(ticks: 30)

        let ball0: [String] = play.log.compactMap { entry in
            switch entry {
            case .ballLaunched(_, 0): "launched"
            case .ball(.contact(let c)) where c.ballID == 0: "contact \(c.brickHit.map(\.description) ?? "wall")"
            case .ball(.board(let e)) where e.ballID == 0:
                switch e.kind {
                case .ringCollected: "ring"
                case .broken(let p): "broken \(p)"
                case .bombFired(let p): "fired \(p)"
                case .blasted(let p, _): "blasted \(p)"
                case .damaged: "damaged"
                }
            default: nil
            }
        }
        #expect(Array(ball0.prefix(6)) == ["launched", "ring", "contact r4c5", "broken r4c5", "fired r4c5", "blasted r4c1"])
    }

    @Test func theLogRunsAcrossTurnsWhileVolleyEventsStartFresh() {
        var play = StagePlay(layout: Layout(startingLines: [Make.line([5: .ring])], lineSequence: [empty, empty]))
        play.launch(aimIndex: up)
        play.finishVolley()
        #expect(play.events.count == 1)
        play.launch(aimIndex: 300)
        play.finishVolley()
        let starts = play.log.compactMap { if case .volleyStarted(let turn, let aim, _, _, let size) = $0 { [turn, aim, size] } else { nil } }
        #expect(starts == [[1, 360, 100], [2, 300, 101]])
        #expect(play.events.isEmpty) // the ring was taken in turn 1
        let resolved = play.log.filter { if case .turnResolved = $0 { true } else { false } }
        #expect(resolved.count == 2)
    }

    @Test func theLogsBoardEventsMatchTheVolleysEvents() {
        let l = Layout(startingLines: [Make.line([3: Make.plain(2), 5: .ring, 6: .brick(Brick(.bomb(.cross), health: 3))])],
                       lineSequence: [empty])
        var play = StagePlay(layout: l)
        play.launch(aimIndex: 330)
        play.finishVolley()
        let fromLog = play.log.compactMap { if case .ball(.board(let e)) = $0 { e } else { nil } }
        #expect(fromLog == play.events)
        #expect(!fromLog.isEmpty)
    }
}

/// Fast-forward runs more ticks per call, never a bigger time step, so the
/// result can't depend on how a volley is split into calls.
@Suite struct FastForwardTests {
    /// A play driven by a fixed list of aims, advancing each volley in calls of
    /// `batch()` ticks.
    static func play(_ layout: Layout, aims: [Int], batch: () -> Int) -> StagePlay {
        var play = StagePlay(layout: layout)
        for aim in aims where play.phase == .aiming {
            play.launch(aimIndex: aim)
            while play.phase == .volley {
                play.advance(ticks: batch())
            }
        }
        return play
    }

    static func randomLayout(seed: UInt64) -> Layout {
        var rng = SeededGenerator(seed: seed)
        func line() -> Line {
            (1...9).map { _ in
                switch rng.next(in: 0...9) {
                case 0...3: .empty
                case 4: .ring
                case 5, 6: .brick(Brick(.plain, health: rng.next(in: 10...150)))
                case 7, 8: .brick(Brick(.triangle(TriangleOrientation.allCases[rng.next(in: 0...3)]), health: rng.next(in: 10...150)))
                default: .brick(Brick(.bomb([BlastShape.row, .column, .cross, .square3x3][rng.next(in: 0...3)]), health: rng.next(in: 10...150)))
                }
            }
        }
        return Layout(startingLines: (0..<6).map { _ in line() }, lineSequence: (0..<4).map { _ in line() })
    }

    @Test(arguments: [UInt64(1), 2, 3])
    func batchSizesOneFourAndSixteenGiveIdenticalPlays(seed: UInt64) {
        let layout = Self.randomLayout(seed: seed)
        var rng = SeededGenerator(seed: seed &* 31)
        let aims = (0..<5).map { _ in rng.next(in: 30...690) }

        let one = Self.play(layout, aims: aims) { 1 }
        let four = Self.play(layout, aims: aims) { 4 }
        let sixteen = Self.play(layout, aims: aims) { 16 }

        #expect(one.log == four.log)
        #expect(one.log == sixteen.log)
        #expect(one.board == four.board && one.board == sixteen.board)
        #expect(one == four && one == sixteen)
        // The test is only worth something if the plays actually did things.
        #expect(one.log.count > 1_000, "seed \(seed): \(one.log.count) log entries")
        #expect(one.lastResolution != nil)
    }

    @Test func unevenBatchesAndWholeVolleysMatchToo() {
        let layout = Self.randomLayout(seed: 4)
        let aims = [100, 620, 360, 45, 500]
        let one = Self.play(layout, aims: aims) { 1 }
        var rng = SeededGenerator(seed: 99)
        let uneven = Self.play(layout, aims: aims) { rng.next(in: 1...37) }
        let whole = Self.play(layout, aims: aims) { 1_000_000 }
        #expect(one == uneven)
        #expect(one == whole)
    }

    @Test func midVolleyStateMatchesAfterTheSameNumberOfTicks() {
        // 100 ticks as 100 x 1, 25 x 4, and 6 x 16 + 4: identical mid-volley.
        let layout = Self.randomLayout(seed: 5)
        var a = StagePlay(layout: layout), b = a, c = a
        for p in [0, 1, 2] {
            switch p {
            case 0: a.launch(aimIndex: 250)
            case 1: b.launch(aimIndex: 250)
            default: c.launch(aimIndex: 250)
            }
        }
        for _ in 0..<100 { a.advance(ticks: 1) }
        for _ in 0..<25 { b.advance(ticks: 4) }
        for _ in 0..<6 { c.advance(ticks: 16) }
        c.advance(ticks: 4)
        #expect(a.phase == .volley)
        #expect(a.volleyTick == 100)
        #expect(a == b && a == c)
    }
}
