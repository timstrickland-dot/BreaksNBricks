import BrickCore
import GameSession
import Observation
import StageFiles
import SwiftUI

/// The game screen's state: one stage being played. Wraps `GameSession`,
/// which holds every rule; this class only adds what the screen needs.
@Observable
final class GameModel {
    let stageName: String
    private(set) var session: GameSession
    /// The toughest and weakest brick in the whole stage, for coloring bricks consistently.
    let toughestBrick: Int
    let weakestBrick: Int
    /// The subway line this stop is on (also set for the advanced stops).
    let subwayLine: Int

    /// Balls (and the launcher ball) are drawn this much larger than their
    /// physics radius, so they read better on the phone: 1.15x
    /// (1.3x looked too large). Visual only: the simulation's ball radius
    /// doesn't change. Debug builds can tune it.
    static let defaultBallDrawScale = 1.15
    private(set) var ballDrawScale = GameModel.defaultBallDrawScale

    /// What the fast-forward button does: "End turn"
    /// resolves the rest of the volley at once; "4x toggle" is the old
    /// fast-forward. Debug builds can switch; Release builds end the turn.
    enum FastForwardMode: String, CaseIterable, Identifiable {
        case endTurn, fourTimesToggle
        var id: String { rawValue }
        var title: String { self == .endTurn ? "End turn" : "4x toggle" }
    }
    var fastForwardMode: FastForwardMode = .endTurn

    /// The first log entry whose effects (the bomb sweep) the screen should
    /// skip: ticks played by "end turn" happen in no visible time.
    private(set) var effectsSkippedThrough = 0

    /// Test only: each volley resolves at once instead of playing out.
    let instantVolleys: Bool

    init(stage: StageFileContents, instantVolleys: Bool = LaunchArguments.instantVolleys) {
        stageName = stage.name
        self.instantVolleys = instantVolleys
        session = GameSession(layout: stage.layout)
        let healths = (stage.layout.startingLines + stage.layout.lineSequence).joined().compactMap { cell -> Int? in
            if case .brick(let b) = cell { b.health } else { nil }
        }
        toughestBrick = max(healths.max() ?? 1, 1)
        weakestBrick = max(healths.min() ?? 1, 1)
        subwayLine = StopName.subwayLine(of: stage.name)
        #if DEBUG
        fastForwardMode = DebugFastForwardMode.stored
        session.fastForwardEndsWithVolley = false
        if let tuned = DebugPlaybackSpeed.stored { session.speed.ticksPerSecond = Int64(tuned) }
        if let size = DebugBallSize.stored { ballDrawScale = size }
        #endif
    }

    var play: StagePlay { session.play }

    var physics: BallPhysics { session.physics }

    // MARK: Input

    /// Where the aim sits along the slider, from 0 at the left end (aiming
    /// straight left) to 1 at the right end (straight right), so the slider
    /// moves the way the aim does.
    var sliderPosition: Double {
        Double(maxAim - session.aimIndex) / Double(maxAim)
    }

    private var maxAim: Int { session.physics.table.aimRange.upperBound }

    private func aimIndex(atSliderPosition position: Double) -> Int {
        maxAim - Int((min(max(position, 0), 1) * Double(maxAim)).rounded())
    }

    /// The finger is on the slider: aim, ready to launch on lift.
    func slide(to position: Double) { session.slide(to: aimIndex(atSliderPosition: position)) }

    /// The finger slid off the slider while still touching the screen: cancel.
    func slideLeftTheSlider() { session.slideLeftTheSlider() }

    func slideEnded() {
        session.slideEnded()
        if instantVolleys { session.finishVolley() }
    }

    /// Accessibility: nudge the aim without launching.
    func nudgeAim(by steps: Int) { session.setAim(session.aimIndex + steps) }

    /// Balls in the volley, live as rings are taken: "100 balls".
    var ballCountText: String {
        let n = play.nextVolleySize
        return n == 1 ? "1 ball" : "\(n) balls"
    }

    func launch() {
        session.launch()
        if instantVolleys { session.finishVolley() }
    }

    func toggleFastForward() { session.fastForward.toggle() }

    /// "End turn": plays the rest of the volley at once, then the usual
    /// end-of-turn resolution happens (ring bonus, win or loss, descent, new
    /// line). The simulation gives identical results at any tick rate.
    func endTurn() {
        guard play.phase == .volley else { return }
        session.finishVolley()
        effectsSkippedThrough = play.log.count
    }

    #if DEBUG
    func setFastForwardMode(_ mode: FastForwardMode) {
        DebugFastForwardMode.store(mode)
        fastForwardMode = mode
        session.fastForward = false
    }

    /// The debug speed control: set (or with nil, reset) normal playback speed,
    /// remembered on the device.
    func setTicksPerSecond(_ value: Int?) {
        DebugPlaybackSpeed.store(value)
        session.speed.ticksPerSecond = Int64(value ?? Int(PlaybackSpeed.standard.ticksPerSecond))
    }

    /// The debug size control: set (or with nil, reset) the drawn ball size,
    /// remembered on the device.
    func setBallDrawScale(_ value: Double?) {
        DebugBallSize.store(value)
        ballDrawScale = value ?? Self.defaultBallDrawScale
    }
    #endif

    func retry() {
        session.retry()
        effectsSkippedThrough = 0
    }

    /// A drag on the board, at `point` in a view of `size` showing the whole board.
    func dragMoved(to point: CGPoint, in size: CGSize) {
        session.dragMoved(to: simulationPoint(point, in: size))
    }

    func dragEnded() {
        session.dragEnded()
        if instantVolleys { session.finishVolley() }
    }

    /// Frame time from the scene. Nothing happens between volleys, and touching
    /// `session` anyway would tell every view that watches it to redraw each
    /// frame, which swallowed taps on the debug panel's pickers.
    func elapse(_ duration: Duration) {
        guard session.play.phase == .volley else { return }
        // The volley speed ramp: playback rate only, the simulation is unchanged.
        session.elapse(duration * FeelSettings.shared.rampMultiplier(atTick: session.play.volleyTick))
    }

    /// A view point (y down) as a board point in simulation units (y up).
    func simulationPoint(_ point: CGPoint, in size: CGSize) -> Vec2 {
        let unitsPerPoint = Double(play.board.width) / Double(size.width)
        return Vec2(Int64((Double(point.x) * unitsPerPoint).rounded()),
                    Int64((Double(size.height - point.y) * unitsPerPoint).rounded()))
    }
}

/// Launch arguments used by the UI tests. Debug builds only: Release builds ignore them.
enum LaunchArguments {
    /// Open test-tiny straight away, and resolve each volley at once, so the
    /// smoke test checks the screens without waiting for volleys to play out.
    #if DEBUG
    static let instantVolleysFlag = "-UITestInstantVolleys"

    static var instantVolleys: Bool { ProcessInfo.processInfo.arguments.contains(instantVolleysFlag) }
    #else
    static let instantVolleys = false
    #endif
}
