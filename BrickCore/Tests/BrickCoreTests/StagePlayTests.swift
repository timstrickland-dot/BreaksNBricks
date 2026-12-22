import Testing
@testable import BrickCore

/// Turns: launching, winning and losing, new lines, rings and the launch point.
/// Board geometry as elsewhere: the launcher starts at the center, x 18432,
/// which is the middle of column 5; aim 360 is straight up.
@Suite struct StagePlayTests {
    let up = 360
    let center: Int64 = 18432

    func layout(_ starting: [Line], then sequence: [Line] = []) -> Layout {
        Layout(startingLines: starting, lineSequence: sequence)
    }
    func line(_ cells: [Int: Cell]) -> Line { Make.line(cells) }
    let empty = Make.emptyLine

    // MARK: Starting state

    @Test func aNewPlayStartsAimingFromTheCenterWithTheStartingVolley() {
        let l = layout([line([1: Make.plain(3)])], then: [empty, empty, empty])
        let play = StagePlay(layout: l)
        #expect(play.phase == .aiming)
        #expect(play.turn == 1)
        #expect(play.launchX == center)
        #expect(play.startingVolley == 100 && play.volleySize == 100 && play.nextVolleySize == 100)
        #expect(play.lineCounter == 3)
        #expect(play.board == Board(layout: l, constants: .v1))
        #expect(play.aimIndex == nil && play.launchDirection == nil)
    }

    // MARK: Launching

    @Test func ballsLaunchOneAfterAnotherAtTheLaunchSpacing() throws {
        var play = StagePlay(layout: layout([], then: [empty]))
        play.launch(aimIndex: up)
        #expect(play.phase == .volley && play.ballsWaiting == 100)
        play.advance(ticks: 1)
        #expect(play.balls.count == 1)
        play.advance(ticks: 2) // ticks 1 and 2; the second ball leaves on tick 2
        try #require(play.balls.count == 2)
        #expect(play.ballsWaiting == 98)
        #expect(play.balls[0].position == Vec2(center, 512 + 3 * 1024))
        #expect(play.balls[1].position == Vec2(center, 512 + 1024))
        #expect(play.balls.allSatisfy { $0.direction == up })
    }

    @Test func theLaunchUsesTheAntiStallRuleAndRemembersTheAim() {
        var play = StagePlay(layout: layout([], then: [empty]))
        play.launch(aimIndex: 0)
        #expect(play.aimIndex == 0)
        #expect(play.launchDirection == 8)
        play.advance(ticks: 1)
        #expect(play.balls[0].direction == 8)
    }

    @Test func aVolleyOnAnEmptyBoardTakesTheExpectedTicks() {
        // Straight up and back: 43 ticks each way from y 512 to 44544. The last
        // ball leaves on tick 198 and lands during tick 198 + 85 = 283.
        var play = StagePlay(layout: layout([], then: [empty]))
        play.launch(aimIndex: up)
        #expect(play.finishVolley() == 284)
        #expect(play.balls.count == 100 && play.ballsInPlay == 0)
        #expect(play.phase == .aiming)
    }

    @Test func advanceStopsWhenTheVolleyEnds() {
        var play = StagePlay(layout: layout([], then: [empty]))
        play.launch(aimIndex: up)
        #expect(play.advance(ticks: 1000) == 284)
        #expect(play.advance(ticks: 10) == 0)
    }

    @Test func theBoardOnlyChangesThroughHitsDuringAVolley() {
        // Nothing descends or spawns until every ball has landed.
        let l = layout([line([1: Make.plain(9)])], then: [line([9: Make.plain(9)])])
        var play = StagePlay(layout: l)
        let before = play.board
        play.launch(aimIndex: up)
        play.advance(ticks: 283)
        #expect(play.phase == .volley && play.ballsInPlay == 1)
        #expect(play.board == before)
        #expect(play.lineCounter == 1)
        play.advance(ticks: 1)
        #expect(play.phase == .aiming)
        #expect(play.board[3, 1] == Make.plain(9) && play.board[2, 9] == Make.plain(9))
    }

    // MARK: Resolution order

    @Test func winIsCheckedBeforeTheBoardDescends() {
        // One brick in the path with 1 health and no lines left: the first ball
        // breaks it, and the turn wins without descending.
        var play = StagePlay(layout: layout([line([5: Make.plain(1)])]))
        play.launch(aimIndex: up)
        play.finishVolley()
        #expect(play.phase == .won)
        #expect(play.lastResolution?.won == true)
        #expect(play.lastResolution?.descended == false)
        #expect(play.lastResolution?.lost == false)
        #expect(play.turn == 1)
    }

    @Test func noWinWhileLinesRemainEvenWithNoBricks() {
        var play = StagePlay(layout: layout([line([5: Make.plain(1)])], then: [line([1: Make.plain(9)])]))
        play.launch(aimIndex: up)
        play.finishVolley()
        #expect(play.phase == .aiming)
        #expect(play.lastResolution == TurnResolution(ringsCollected: 0, won: false, descended: true,
                                                      ringsLostAtWarningRow: [], spawnedLine: true, lost: false,
                                                      launchX: center))
        #expect(play.lineCounter == 0)
        #expect(play.board[2, 1] == Make.plain(9))
        #expect(play.turn == 2)
    }

    @Test func aBrickReachingTheWarningRowLoses() {
        // Nine starting lines fill rows 2 to 10; a tough brick in row 10 (column
        // 1, off the path) descends into the warning row.
        let starting = Array(repeating: empty, count: 8) + [line([1: Make.plain(1_000)])]
        var play = StagePlay(layout: layout(starting, then: [empty]))
        play.launch(aimIndex: up)
        play.finishVolley()
        #expect(play.phase == .lost)
        #expect(play.lastResolution?.lost == true && play.lastResolution?.won == false)
        #expect(play.board[11, 1] == Make.plain(1_000))
        #expect(play.turn == 1)
    }

    @Test func linesSpawnInOrderAndTheCounterStopsAtZero() {
        let a = line([1: Make.plain(7)]), b = line([2: Make.plain(8)])
        var play = StagePlay(layout: layout([], then: [a, b]))
        var spawned: [Bool] = []
        for _ in 0..<3 {
            play.launch(aimIndex: up)
            play.finishVolley()
            spawned.append(play.lastResolution!.spawnedLine)
        }
        #expect(spawned == [true, true, false])
        #expect(play.lineCounter == 0)
        #expect(play.board[4, 1] == Make.plain(7))
        #expect(play.board[3, 2] == Make.plain(8))
        #expect(play.phase == .aiming && play.turn == 4)
    }

    // MARK: Rings and volley sizes

    @Test func ringsCountLiveAndJoinTheNextVolley() {
        var play = StagePlay(layout: layout([Array(repeating: .empty, count: 4) + [.ring] + Array(repeating: .empty, count: 4)],
                                            then: [empty, empty]))
        play.launch(aimIndex: up)
        play.advance(ticks: 60)
        #expect(play.volleySize == 100 && play.nextVolleySize == 101) // live, mid-volley
        play.finishVolley()
        #expect(play.lastResolution?.ringsCollected == 1)
        #expect(play.volleySize == 101 && play.nextVolleySize == 101)
        play.launch(aimIndex: up)
        play.finishVolley()
        #expect(play.balls.count == 101)
        #expect(play.startingVolley == 100)
    }


    // MARK: Launch point

    @Test func theLauncherMovesToWhereTheFirstBallLanded() {
        // On an empty board the real volley matches the preview, so the first
        // ball lands where the preview ends.
        let l = layout([], then: [empty, empty])
        var play = StagePlay(layout: l)
        let aim = 200
        let landing = play.physics.preview(aimIndex: aim, launchX: center, board: play.board, maxTicks: 10_000).points.last!
        play.launch(aimIndex: aim)
        play.finishVolley()
        #expect(play.launchX == landing.x)
        #expect(play.launchX != center)
        #expect(play.lastResolution?.launchX == landing.x)

        // The next volley leaves from there.
        play.launch(aimIndex: up)
        play.advance(ticks: 1)
        #expect(play.balls[0].position == Vec2(landing.x, 512 + 1024))
    }

    @Test func itIsTheFirstBallToLandNotTheLast() throws {
        // A row of 1-health bricks across row 9: ball 0 hits one and drops back
        // early; later balls go through the gap it made and land somewhere else.
        let l = layout(Array(repeating: empty, count: 7) + [line(Dictionary(uniqueKeysWithValues: (1...9).map { ($0, Make.plain(1)) }))],
                       then: [empty])
        var play = StagePlay(layout: l)
        play.launch(aimIndex: 300)
        play.finishVolley()
        let first = try #require(play.balls.first)
        let last = try #require(play.balls.last)
        #expect(play.launchX == first.position.x)
        #expect(last.position.x != first.position.x, "the test needs the first and last landings to differ")
    }

    @Test func theFixedCenterPolicyKeepsTheLauncherInTheMiddle() {
        var play = StagePlay(layout: layout([], then: [empty, empty]), launchPolicy: .fixedCenter)
        play.launch(aimIndex: 200)
        play.finishVolley()
        #expect(play.launchX == center)
    }

    // MARK: Determinism and whole stages

    @Test func theSameAimsGiveTheSamePlay() {
        let l = layout([line([3: Make.plain(40), 4: .brick(Brick(.triangle(.bottomLeft), health: 30)), 7: .ring]),
                        line([6: .brick(Brick(.bomb(.row), health: 20))])],
                       then: [line([2: Make.plain(15)]), line([8: .ring])])
        var a = StagePlay(layout: l)
        var b = StagePlay(layout: l)
        for aim in [250, 470, 333] where a.phase == .aiming {
            a.launch(aimIndex: aim)
            b.launch(aimIndex: aim)
            a.finishVolley()
            b.finishVolley()
            #expect(a == b)
        }
        #expect(a.events.count > 0)
    }

    @Test func randomStagesPlayToAnEndWithConsistentState() {
        var rng = SeededGenerator(seed: 6)
        var outcomes: [StagePlay.Phase] = []
        for stage in 0..<4 {
            // Every other stage has bricks too tough to clear, so it loses.
            let health = stage % 2 == 0 ? 5...60 : 300...3_000
            func randomLine() -> Line {
                (1...9).map { _ in
                    switch rng.next(in: 0...9) {
                    case 0...4: .empty
                    case 5: .ring
                    case 6, 7: .brick(Brick(.plain, health: rng.next(in: health)))
                    case 8: .brick(Brick(.triangle(TriangleOrientation.allCases[rng.next(in: 0...3)]), health: rng.next(in: health)))
                    default: .brick(Brick(.bomb([BlastShape.row, .column, .cross, .square3x3][rng.next(in: 0...3)]), health: rng.next(in: health)))
                    }
                }
            }
            let l = layout((0..<4).map { _ in randomLine() }, then: (0..<3).map { _ in randomLine() })
            var play = StagePlay(layout: l)
            let rings = play.board.positions.filter { play.board[$0] == .ring }.count
                + l.lineSequence.joined().filter { $0 == .ring }.count
            var ringsSeen = 0
            for _ in 0..<15 where play.phase == .aiming {
                let counter = play.lineCounter, volley = play.volleySize
                play.launch(aimIndex: rng.next(in: 40...680))
                play.finishVolley()
                let res = play.lastResolution!
                #expect(play.balls.count == volley)
                #expect(play.lineCounter == max(0, counter - (res.spawnedLine ? 1 : 0)) && play.lineCounter >= 0)
                #expect(play.volleySize == volley + res.ringsCollected)
                #expect(!(res.won && res.lost))
                if res.won { #expect(!play.board.hasBricks && play.lineCounter == 0) }
                #expect(res.lost == play.board.brickInWarningRow)
                #expect(play.launchX >= 512 && play.launchX <= 9 * 4096 - 512)
                ringsSeen += res.ringsCollected + res.ringsLostAtWarningRow.count
            }
            // Every ring that has entered the board is taken, lost at the
            // warning row, or still on the board.
            let notYetSpawned = l.lineSequence.suffix(play.lineCounter).joined().filter { $0 == .ring }.count
            #expect(ringsSeen + play.board.positions.filter { play.board[$0] == .ring }.count + notYetSpawned == rings)
            outcomes.append(play.phase)
        }
        print("StagePlayTests random stage outcomes: \(outcomes)")
        #expect(outcomes == [.won, .lost, .won, .lost])
    }
}

@Suite struct DescendTests {
    @Test func everythingMovesDownOneRowAndTheBufferRowEmpties() {
        var board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        board[1, 1] = Make.plain(1) // (shouldn't happen in play, but it must still move)
        board[2, 3] = Make.plain(2)
        board[9, 4] = .ring
        board[10, 5] = .ring
        board[10, 6] = Make.plain(3)
        let lost = board.descend()
        #expect(lost == [CellPosition(row: 11, column: 5)])
        #expect(board[2, 1] == Make.plain(1) && board[1, 1] == .empty)
        #expect(board[3, 3] == Make.plain(2))
        #expect(board[10, 4] == .ring)
        #expect(board[11, 5] == .empty)
        #expect(board[11, 6] == Make.plain(3))
        #expect(board.brickInWarningRow)
    }
}
