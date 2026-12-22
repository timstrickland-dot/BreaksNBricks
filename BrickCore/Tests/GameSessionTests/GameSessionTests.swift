import Testing
@testable import BrickCore
@testable import GameSession

@Suite struct GameSessionTests {
    let empty: Line = Array(repeating: .empty, count: 9)
    func layout() -> Layout { Layout(startingLines: [], lineSequence: [empty, empty, empty]) }
    func line(_ cells: [Int: Cell]) -> Line { (1...9).map { cells[$0] ?? .empty } }

    // MARK: Real-time ticks

    /// Feeds `frames` frames spread evenly over `total`, the way the app will:
    /// each frame's duration is the difference between two clock readings, so
    /// the durations add up to exactly `total`. (Dividing a second by 60 and
    /// adding it up 60 times would not: a 60th of a second isn't exact.)
    func elapseFrames(_ session: inout GameSession, _ frames: Int, over total: Duration) -> Int {
        var ticks = 0
        var previous = Duration.zero
        for frame in 1...frames {
            let now = total * frame / frames
            ticks += session.elapse(now - previous)
            previous = now
        }
        return ticks
    }

    @Test func theStandardSpeedIsFiftyTicksASecondWithFourTimesFastForward() {
        // Tuned by hand on a device. Playback only; the
        // simulation's speed per tick is unchanged.
        #expect(PlaybackSpeed.standard.ticksPerSecond == 50)
        #expect(PlaybackSpeed.standard.fastForwardMultiplier == 4)
    }

    @Test func fiftyTicksPerSecondWhateverTheFrameRate() {
        // Ticks follow elapsed time, so 60 Hz and 120 Hz screens both get 50
        // ticks in a second.
        for framesPerSecond in [60, 120, 90, 24] {
            var session = GameSession(layout: layout())
            session.launch()
            #expect(elapseFrames(&session, framesPerSecond, over: .seconds(1)) == 50, "\(framesPerSecond) Hz")
            #expect(elapseFrames(&session, framesPerSecond * 3, over: .seconds(3)) == 150, "\(framesPerSecond) Hz, 3 s")
        }
    }

    @Test func changingTheSpeedMidVolleyTakesEffectAtOnceAndChangesNoRules() {
        // The debug speed control: switch to 90 ticks a second mid-volley.
        var session = GameSession(layout: layout())
        session.launch()
        #expect(elapseFrames(&session, 60, over: .seconds(1)) == 50)
        session.speed.ticksPerSecond = 90
        #expect(elapseFrames(&session, 60, over: .seconds(1)) == 90)
        var direct = StagePlay(layout: layout())
        direct.launch(aimIndex: session.play.aimIndex!)
        direct.finishVolley()
        while session.play.phase == .volley { session.elapse(.milliseconds(30)) }
        #expect(session.play == direct)
    }

    @Test func fastForwardIsFourTimesAsFast() {
        var session = GameSession(layout: layout())
        session.launch()
        session.fastForward = true
        #expect(elapseFrames(&session, 120, over: .seconds(1)) == 200)
    }

    @Test func leftoverTimeCarriesOverExactly() {
        // A seventh of a tick per call, over 3 seconds (exactly 150 ticks): no
        // tick gained or lost to rounding.
        var session = GameSession(layout: layout())
        session.launch()
        #expect(elapseFrames(&session, 7 * 150, over: .seconds(3)) == 150)
    }

    @Test func noTicksWhileAiming() {
        var session = GameSession(layout: layout())
        #expect(session.elapse(.seconds(1)) == 0)
        #expect(session.play.volleyTick == 0)
    }

    @Test func aLongPauseDoesNotRaceToCatchUp() {
        var session = GameSession(layout: layout())
        session.launch()
        #expect(session.elapse(.seconds(10)) == 12) // capped at 0.25 s of play: 12.5 ticks, the rest carried
    }

    @Test func aVolleyEndingMidFrameStopsThereAndTheRestOfTheFrameIsDropped() {
        var session = GameSession(layout: layout())
        session.launch()
        var ticks = 0
        while session.play.phase == .volley { ticks += session.elapse(.milliseconds(100)) }
        #expect(ticks == 284) // the whole volley straight up, as in StagePlayTests
        #expect(session.play.phase == .aiming)
        #expect(session.elapse(.seconds(1)) == 0)
    }

    @Test func theSessionChangesNoRules() {
        // Driven through the session with uneven frames, the play equals a
        // StagePlay given the same aims.
        let l = Layout(startingLines: [line([3: .brick(Brick(.plain, health: 30)), 5: .ring, 7: .brick(Brick(.triangle(.topLeft), health: 20))])],
                       lineSequence: [line([1: .brick(Brick(.bomb(.cross), health: 9))]), empty])
        var session = GameSession(layout: l)
        var direct = StagePlay(layout: l)
        var frame = 0
        for aim in [300, 420, 360] where session.play.phase == .aiming {
            session.setAim(aim)
            session.launch()
            direct.launch(aimIndex: aim)
            direct.finishVolley()
            while session.play.phase == .volley {
                session.elapse(.milliseconds([7, 16, 33, 8][frame % 4]))
                frame += 1
            }
        }
        #expect(session.play == direct)
    }

    // MARK: Aiming

    @Test func liftingOffTheSliderLaunches() {
        var session = GameSession(layout: layout())
        session.slide(to: 200)
        session.slide(to: 240)
        #expect(session.aimIndex == 240 && session.drag == .aiming)
        #expect(session.play.phase == .aiming)
        session.slideEnded()
        #expect(session.play.phase == .volley)
        #expect(session.play.aimIndex == 240)
    }

    @Test func slidingOffTheSliderCancelsAndHidesThePreview() {
        var session = GameSession(layout: layout())
        session.slide(to: 300)
        #expect(session.preview != nil)
        session.slideLeftTheSlider()
        #expect(session.drag == .cancelled)
        #expect(session.preview == nil)
        session.slideEnded()
        #expect(session.play.phase == .aiming)
        #expect(session.drag == .none && session.preview != nil)
        // Sliding back onto the slider before lifting aims again.
        session.slide(to: 310)
        session.slideLeftTheSlider()
        session.slide(to: 320)
        session.slideEnded()
        #expect(session.play.aimIndex == 320)
    }

    @Test func aCancelledBoardDragHidesThePreviewToo() {
        var session = GameSession(layout: layout())
        session.dragMoved(to: session.launcherPosition + Vec2(0, -100))
        #expect(session.preview == nil)
    }

    @Test func theSliderAimsWithinTheUpwardHalfAndDoesNotLaunch() {
        var session = GameSession(layout: layout())
        session.setAim(200)
        #expect(session.aimIndex == 200)
        session.setAim(-5)
        #expect(session.aimIndex == 0)
        session.setAim(900)
        #expect(session.aimIndex == 720)
        #expect(session.play.phase == .aiming)
    }

    @Test func dragAimsTowardTheFingerAndLiftingLaunches() {
        var session = GameSession(layout: layout())
        let launcher = session.launcherPosition
        session.dragMoved(to: launcher + Vec2(0, 10_000))
        #expect(session.aimIndex == 360 && session.drag == .aiming)
        session.dragMoved(to: launcher + Vec2(-5_000, 5_000))
        #expect(session.aimIndex == 540) // up-left, 45 degrees
        session.dragEnded()
        #expect(session.play.phase == .volley)
        #expect(session.play.aimIndex == 540)
        #expect(session.drag == .none)
    }

    @Test func draggingBelowTheLauncherCancels() {
        var session = GameSession(layout: layout())
        let launcher = session.launcherPosition
        session.dragMoved(to: launcher + Vec2(3_000, 8_000))
        let aim = session.aimIndex
        session.dragMoved(to: launcher + Vec2(3_000, -100))
        #expect(session.drag == .cancelled)
        #expect(session.aimIndex == aim) // the aim stays where it was
        session.dragEnded()
        #expect(session.play.phase == .aiming)
        // Dragging back above it aims again.
        session.dragMoved(to: launcher + Vec2(0, 100))
        #expect(session.drag == .aiming)
    }

    @Test func noAimingOrLaunchingDuringAVolley() {
        var session = GameSession(layout: layout())
        session.launch()
        session.setAim(100)
        session.dragMoved(to: Vec2(0, 30_000))
        #expect(session.aimIndex == 360 && session.drag == .none)
        let before = session.play
        session.launch()
        #expect(session.play == before)
    }

    @Test func thePreviewIsThePhysicsPreviewAndOnlyWhileAiming() {
        var session = GameSession(layout: layout())
        session.setAim(250)
        #expect(session.preview == session.physics.preview(aimIndex: 250, launchX: session.play.launchX, board: session.play.board,
                                                           length: .toFirstBrick))
        session.launch()
        #expect(session.preview == nil)
    }

    // MARK: State for the screen

    @Test func watchTheGapWhenABrickIsOneRowFromTheWarningRow() {
        let nearly = Layout(startingLines: Array(repeating: empty, count: 8) + [line([9: .brick(Brick(.plain, health: 5))])],
                            lineSequence: [empty])
        #expect(GameSession(layout: nearly).watchTheGap)
        let far = Layout(startingLines: Array(repeating: empty, count: 7) + [line([9: .brick(Brick(.plain, health: 5))])],
                         lineSequence: [empty])
        #expect(!GameSession(layout: far).watchTheGap)
    }

    @Test func finishingAVolleyAtOnceEndsWhereRealTimeWould() {
        var instant = GameSession(layout: layout())
        var timed = GameSession(layout: layout())
        instant.launch()
        timed.launch()
        instant.finishVolley()
        while timed.play.phase == .volley { timed.elapse(.milliseconds(50)) }
        #expect(instant.play == timed.play)
    }

    @Test func fastForwardLastsOneVolleyOnly() {
        // Fast-forward lasts one volley; it does not stay on across volleys.
        var session = GameSession(layout: layout())
        #expect(!session.fastForward)
        session.fastForward = true
        session.launch()
        #expect(session.fastForward) // on during the volley
        session.finishVolley()
        #expect(!session.fastForward) // off as soon as it ends
        session.launch()
        #expect(!session.fastForward) // the next volley starts at normal speed
        while session.play.phase == .volley { session.elapse(.milliseconds(100)) }
        session.fastForward = true // turned on while aiming, it still lasts the one volley
        session.launch()
        while session.play.phase == .volley { session.elapse(.milliseconds(100)) }
        #expect(!session.fastForward)
        session.fastForward = true
        session.retry()
        #expect(!session.fastForward)
    }

    @Test func retryStartsTheStageAgain() {
        var session = GameSession(layout: layout())
        session.launch()
        session.elapse(.milliseconds(200))
        session.retry()
        #expect(session.play == StagePlay(layout: layout()))
        #expect(session.elapse(.seconds(1)) == 0)
    }
}

@Suite struct BlastPlanTests {
    func at(_ row: Int, _ column: Int) -> CellPosition { CellPosition(row: row, column: column) }

    @Test func aSingleBombSweepsFromTheStartAndReachesBricksByDistance() {
        let events: [BoardEvent.Kind] = [
            .broken(at(4, 5)), .bombFired(at(4, 5)),
            .blasted(at(4, 3), byBomb: at(4, 5)), .blasted(at(4, 8), byBomb: at(4, 5)),
        ]
        let plan = BlastPlan.make(from: events) { _ in .row }
        #expect(plan.sweeps == [BlastPlan.Sweep(origin: at(4, 5), shape: .row, startStep: 0)])
        #expect(plan.flashes == [BlastPlan.Flash(cell: at(4, 3), step: 2), BlastPlan.Flash(cell: at(4, 8), step: 3)])
    }

    @Test func aChainStartsEachSweepWhenTheLastOneReachesTheNextBomb() {
        // Bomb A at (4,2) catches bomb B at (4,6); B's column blast catches (7,6).
        let events: [BoardEvent.Kind] = [
            .broken(at(4, 2)), .bombFired(at(4, 2)),
            .blasted(at(4, 6), byBomb: at(4, 2)),
            .bombFired(at(4, 6)),
            .blasted(at(7, 6), byBomb: at(4, 6)),
        ]
        let shapes = [at(4, 2): BlastShape.row, at(4, 6): BlastShape.column]
        let plan = BlastPlan.make(from: events) { shapes[$0] }
        #expect(plan.sweeps.map(\.startStep) == [0, 4])
        #expect(plan.flashes == [BlastPlan.Flash(cell: at(4, 6), step: 4), BlastPlan.Flash(cell: at(7, 6), step: 7)])
    }

    @Test func separateBombsEachStartAtZeroAndOtherEventsAreIgnored() {
        let events: [BoardEvent.Kind] = [
            .damaged(at(2, 2), healthLeft: 3), .ringCollected(at(3, 3)),
            .bombFired(at(5, 1)), .bombFired(at(6, 9)),
        ]
        let plan = BlastPlan.make(from: events) { _ in .cross }
        #expect(plan.sweeps.map(\.startStep) == [0, 0])
        #expect(plan.flashes.isEmpty)
    }

    @Test func aBombWithNoKnownShapeDrawsNoSweepButItsBricksStillFlash() {
        let events: [BoardEvent.Kind] = [.bombFired(at(4, 5)), .blasted(at(5, 6), byBomb: at(4, 5))]
        let plan = BlastPlan.make(from: events) { _ in nil }
        #expect(plan.sweeps.isEmpty)
        #expect(plan.flashes == [BlastPlan.Flash(cell: at(5, 6), step: 1)])
    }
}
