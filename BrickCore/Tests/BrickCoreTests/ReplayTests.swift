import Testing
@testable import BrickCore

/// Replays, the event log's text form and its fingerprint.
@Suite struct FingerprintTests {
    @Test func fnv1aMatchesThePublishedReferenceValues() {
        #expect(Fingerprint.fnv1a64("") == 0xCBF2_9CE4_8422_2325)
        #expect(Fingerprint.fnv1a64("a") == 0xAF63_DC4C_8601_EC8C)
        #expect(Fingerprint.fnv1a64("foobar") == 0x8594_4171_F739_67E8)
    }

    @Test func continuingMatchesHashingInOneGo() {
        #expect(Fingerprint.fnv1a64("bar", continuing: Fingerprint.fnv1a64("foo")) == Fingerprint.fnv1a64("foobar"))
    }

    @Test func hexIsSixteenDigits() {
        #expect(Fingerprint.hex(0) == "0000000000000000")
        #expect(Fingerprint.hex(0xAF63_DC4C_8601_EC8C) == "af63dc4c8601ec8c")
    }

    @Test func aLogIsHashedLineByLine() {
        let log: [GameEvent] = [.ballLaunched(tick: 0, ballID: 0), .ballLaunched(tick: 2, ballID: 1)]
        #expect(Fingerprint.of(log) == Fingerprint.fnv1a64("launch tick=0 ball=0\nlaunch tick=2 ball=1\n"))
        #expect(Fingerprint.of([]) == Fingerprint.offsetBasis)
    }
}

@Suite struct CanonicalTextTests {
    let p = CellPosition(row: 5, column: 3)

    @Test func everyKindOfEventHasAFixedTextForm() {
        let cases: [(GameEvent, String)] = [
            (.volleyStarted(turn: 2, aimIndex: 0, direction: 8, launchX: 18432, volleySize: 101),
             "volley turn=2 aim=0 dir=8 x=18432 balls=101"),
            (.ballLaunched(tick: 4, ballID: 2), "launch tick=4 ball=2"),
            (.ball(.contact(Contact(tick: 7, subtick: 512, ballID: 1, position: Vec2(100, -3),
                                    surfaces: [.leftWall, .brickFace(p, .diagonal), .brickCorner(p, .topRight)], brickHit: p))),
             "contact tick=7 sub=512 ball=1 at=100,-3 hit=r5c3 on=leftWall|face:r5c3:diagonal|corner:r5c3:topRight"),
            (.ball(.contact(Contact(tick: 9, subtick: 0, ballID: 0, position: Vec2(512, 512), surfaces: [.floor], brickHit: nil))),
             "contact tick=9 sub=0 ball=0 at=512,512 hit=- on=floor"),
            (.ball(.board(BoardEvent(tick: 1, subtick: 2, ballID: 3, kind: .damaged(p, healthLeft: 4)))),
             "board tick=1 sub=2 ball=3 damaged r5c3 left=4"),
            (.ball(.board(BoardEvent(tick: 1, subtick: 2, ballID: 3, kind: .broken(p)))), "board tick=1 sub=2 ball=3 broken r5c3"),
            (.ball(.board(BoardEvent(tick: 1, subtick: 2, ballID: 3, kind: .bombFired(p)))), "board tick=1 sub=2 ball=3 fired r5c3"),
            (.ball(.board(BoardEvent(tick: 1, subtick: 2, ballID: 3, kind: .blasted(p, byBomb: CellPosition(row: 5, column: 9))))),
             "board tick=1 sub=2 ball=3 blasted r5c3 by=r5c9"),
            (.ball(.board(BoardEvent(tick: 1, subtick: 2, ballID: 3, kind: .ringCollected(p)))), "board tick=1 sub=2 ball=3 ring r5c3"),
            (.turnResolved(turn: 1, ticks: 284, TurnResolution(ringsCollected: 2, won: false, descended: true,
                                                               ringsLostAtWarningRow: [CellPosition(row: 11, column: 1), CellPosition(row: 11, column: 4)],
                                                               spawnedLine: true, lost: false, launchX: 20000)),
             "resolved turn=1 ticks=284 rings=2 won=0 descended=1 lostRings=r11c1|r11c4 spawned=1 lost=0 x=20000"),
            (.turnResolved(turn: 3, ticks: 10, TurnResolution(ringsCollected: 0, won: true, descended: false,
                                                              ringsLostAtWarningRow: [], spawnedLine: false, lost: false, launchX: 512)),
             "resolved turn=3 ticks=10 rings=0 won=1 descended=0 lostRings=- spawned=0 lost=0 x=512"),
        ]
        for (event, text) in cases {
            #expect(event.canonicalText == text)
        }
    }

    @Test func everySurfaceNameIsDistinct() {
        let surfaces: [Surface] = [.leftWall, .rightWall, .topWall, .floor]
            + [BrickFace.left, .right, .top, .bottom, .diagonal].map { .brickFace(p, $0) }
            + CellCorner.allCases.map { .brickCorner(p, $0) }
        let names = surfaces.map(GameEvent.code)
        #expect(Set(names).count == surfaces.count)
    }
}

@Suite struct ReplayTests {
    let layout = Layout(
        startingLines: [Make.line([2: Make.plain(30), 5: .ring, 8: .brick(Brick(.triangle(.bottomRight), health: 25))]),
                        Make.line([4: .brick(Brick(.bomb(.cross), health: 12)), 6: Make.plain(40)])],
        lineSequence: [Make.line([1: Make.plain(20), 9: Make.plain(20)]), Make.emptyLine])

    func replay(_ aims: [Int]) -> Replay { Replay(stageName: "replay-test", layoutVersion: 1, aims: aims) }

    @Test func aReplayPlaysUntilTheStageEnds() throws {
        let result = try replay(Array(repeating: 330, count: 40)).run(on: layout)
        #expect(result.outcome == .won || result.outcome == .lost)
        #expect(result.turnsPlayed < 40)
        #expect(result.logEntries > 500)
    }

    @Test func aReplayStopsWhenTheAimsRunOut() throws {
        let result = try replay([300, 420]).run(on: layout)
        #expect(result.outcome == .aiming)
        #expect(result.turnsPlayed == 2)
    }

    @Test func theResultDoesNotDependOnTicksPerCall() throws {
        let r = replay([300, 420, 360, 250, 470])
        let whole = try r.run(on: layout)
        for ticks in [1, 4, 16, 37] {
            #expect(try r.run(on: layout, ticksPerCall: ticks) == whole, "\(ticks) ticks per call")
        }
    }

    @Test func theFingerprintIsTheLogsFingerprint() throws {
        var play = StagePlay(layout: layout)
        for aim in [300, 420] {
            play.launch(aimIndex: aim)
            play.finishVolley()
        }
        #expect(try replay([300, 420]).run(on: layout).fingerprint == Fingerprint.of(play.log))
    }

    @Test func anyChangeChangesTheFingerprint() throws {
        let base = try replay([300, 420, 360]).run(on: layout).fingerprint
        #expect(try replay([300, 421, 360]).run(on: layout).fingerprint != base) // one aim step
        var tougher = layout
        tougher.startingLines[1][5] = Make.plain(41) // one more hit on one brick
        #expect(try replay([300, 420, 360]).run(on: tougher).fingerprint != base)
    }

    @Test func mismatchesAndBadAimsAreRejected() {
        #expect(throws: Replay.Problem.layoutVersionMismatch(replay: 2, layout: 1)) {
            try Replay(stageName: "x", layoutVersion: 2, aims: [360]).run(on: layout)
        }
        #expect(throws: Replay.Problem.simulationVersionMismatch(replay: 99, current: SimulationVersion.current)) {
            try Replay(stageName: "x", layoutVersion: 1, simulationVersion: 99, aims: [360]).run(on: layout)
        }
        #expect(throws: Replay.Problem.aimOutOfRange(turn: 1, aim: 721)) {
            try replay([360, 721]).run(on: layout)
        }
    }
}
