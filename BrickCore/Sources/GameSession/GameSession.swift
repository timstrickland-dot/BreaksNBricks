import BrickCore

/// How fast a play runs on screen: simulation ticks per second of real time.
///
/// From the design doc: 50 ticks per second (tuned by hand on a device with
/// the debug speed control), fast-forward 4x, both tunable. Only the playback rate changes; the
/// simulation's speed per tick doesn't, so stage files, bot results and golden
/// replays are unaffected.
/// Ticks follow elapsed time, never the display's frame rate, so the game runs
/// at the same speed on 60 Hz and 120 Hz screens.
public struct PlaybackSpeed: Hashable, Sendable {
    public var ticksPerSecond: Int64
    public var fastForwardMultiplier: Int64
    /// The most real time one `elapse` call may simulate. After a long pause
    /// (the app was in the background, a debugger stopped it) the play carries
    /// on from where it was instead of racing to catch up.
    public var maximumCatchUp: Duration

    public init(ticksPerSecond: Int64, fastForwardMultiplier: Int64, maximumCatchUp: Duration) {
        self.ticksPerSecond = ticksPerSecond
        self.fastForwardMultiplier = fastForwardMultiplier
        self.maximumCatchUp = maximumCatchUp
    }

    public static let standard = PlaybackSpeed(ticksPerSecond: 50, fastForwardMultiplier: 4, maximumCatchUp: .milliseconds(250))
}

/// A play of one stage, as the game screen drives it.
///
/// The screen reports elapsed time and the player's input; the session turns
/// time into whole simulation ticks and passes input to the play. It never
/// changes a rule: everything that happens is decided by `StagePlay`.
///
/// **Aiming.** Both ways of aiming launch when the finger lifts (UI doc,
/// Oct 22). On the board, a drag aims from the launcher toward the finger;
/// dragging back below the launcher cancels. On the slider, sliding sets the
/// aim; sliding the finger off the slider while still touching the screen
/// cancels. While a drag is cancelled the preview is hidden, so the player can
/// see it; lifting then launches nothing.
public struct GameSession: Sendable {
    public let layout: Layout
    public let physics: BallPhysics
    /// Changeable mid-play (the debug speed control); takes effect from the next tick.
    public var speed: PlaybackSpeed

    public private(set) var play: StagePlay
    /// The current aim, shown by the preview. Kept between turns.
    public private(set) var aimIndex: Int
    /// Fast-forward is a toggle. By default it lasts one volley (see
    /// `fastForwardEndsWithVolley`), and it is off at the start of each stop,
    /// including a retry.
    public var fastForward: Bool
    /// Whether fast-forward turns itself off when a volley ends.
    /// Debug builds of the app turn this off for the "4x toggle" mode: it then stays on until
    /// the stop starts again.
    public var fastForwardEndsWithVolley = true
    public private(set) var drag: DragState

    public enum DragState: Hashable, Sendable {
        case none
        /// A drag (on the board or the slider) that will launch at the current
        /// aim when the finger lifts.
        case aiming
        /// The finger is below the launcher, or off the slider: lifting launches nothing.
        case cancelled
    }

    /// Play time not yet turned into ticks, kept exactly: attoseconds of real
    /// time (Duration's own unit) times ticks per second and fast-forward. A
    /// tick is 10^18 of these. 128 bits, so a quarter second at 4x fits.
    private var pendingTickAttoseconds: Int128 = 0

    public init(layout: Layout, physics: BallPhysics = BallPhysics(), speed: PlaybackSpeed = .standard) {
        self.layout = layout
        self.physics = physics
        self.speed = speed
        play = StagePlay(layout: layout, physics: physics)
        aimIndex = physics.table.count / 4 // straight up
        fastForward = false
        drag = .none
    }

    public var canAim: Bool { play.phase == .aiming }

    // MARK: Aiming and launching

    /// Sets the aim without launching, clamped to the upward half (for
    /// accessibility adjustments and tests).
    public mutating func setAim(_ index: Int) {
        guard canAim else { return }
        aimIndex = min(max(index, physics.table.aimRange.lowerBound), physics.table.aimRange.upperBound)
    }

    /// The finger is on the slider at `index`: aim there, ready to launch on lift.
    public mutating func slide(to index: Int) {
        guard canAim else { return }
        setAim(index)
        drag = .aiming
    }

    /// The finger slid off the slider while still on the screen: cancel.
    public mutating func slideLeftTheSlider() {
        guard canAim, drag != .none else { return }
        drag = .cancelled
    }

    /// The finger lifted from the slider: launch unless cancelled.
    public mutating func slideEnded() { dragEnded() }

    /// The launcher's position on the floor, in simulation units.
    public var launcherPosition: Vec2 { Vec2(play.launchX, physics.constants.ballRadius) }

    /// A drag moved to `point` (simulation units, y up). Above the launcher it
    /// aims toward the point; at or below the launcher it cancels.
    public mutating func dragMoved(to point: Vec2) {
        guard canAim else { return }
        let offset = point - launcherPosition
        guard offset.y > 0 else {
            drag = .cancelled
            return
        }
        aimIndex = min(physics.table.nearestIndex(to: offset), physics.table.aimRange.upperBound)
        drag = .aiming
    }

    /// The finger lifted: launch unless the drag was cancelled.
    public mutating func dragEnded() {
        let wasAiming = drag == .aiming
        drag = .none
        if wasAiming { launch() }
    }

    /// Launches the volley at the current aim (the launch button, or a drag ending).
    public mutating func launch() {
        guard canAim else { return }
        play.launch(aimIndex: aimIndex)
        pendingTickAttoseconds = 0
    }

    /// How much of the path the preview shows: up to the first brick.
    /// One place to change it.
    public static let previewLength = AimPreview.Length.toFirstBrick

    /// The dotted aim preview for the current aim, while aiming. Hidden while
    /// a drag is cancelled.
    public var preview: AimPreview? {
        guard canAim, drag != .cancelled else { return nil }
        return physics.preview(aimIndex: aimIndex, launchX: play.launchX, board: play.board, length: Self.previewLength)
    }

    // MARK: Time

    /// Real time passed. Runs the whole ticks it adds up to (`speed.ticksPerSecond`
    /// per second, times 4 with fast-forward), carrying the remainder to the next call.
    /// Returns the ticks run.
    @discardableResult
    public mutating func elapse(_ duration: Duration) -> Int {
        guard play.phase == .volley, duration > .zero else { return 0 }
        let clamped = min(duration, speed.maximumCatchUp)
        let attoseconds = Int128(clamped.components.seconds) * 1_000_000_000_000_000_000 + Int128(clamped.components.attoseconds)
        let rate = Int128(speed.ticksPerSecond * (fastForward ? speed.fastForwardMultiplier : 1))
        pendingTickAttoseconds += attoseconds * rate
        let ticks = pendingTickAttoseconds / 1_000_000_000_000_000_000
        pendingTickAttoseconds -= ticks * 1_000_000_000_000_000_000
        let ran = play.advance(ticks: Int(ticks))
        if play.phase != .volley { endVolley() }
        return ran
    }

    /// Runs the rest of the volley at once, however long it would take. For
    /// tests that only need to see where a volley ends.
    public mutating func finishVolley() {
        guard play.phase == .volley else { return }
        play.finishVolley()
        endVolley()
    }

    /// Fast-forward lasts one volley: when the
    /// volley ends it turns off, and the next one starts at normal speed.
    private mutating func endVolley() {
        if fastForwardEndsWithVolley { fastForward = false }
        pendingTickAttoseconds = 0
    }

    // MARK: State for the screen

    /// "Watch the gap": a brick is one row from the warning row.
    public var watchTheGap: Bool {
        let row = play.board.warningRow - 1
        return (1...play.board.columns).contains { if case .brick = play.board[row, $0] { true } else { false } }
    }

    /// Starts the stage again from the beginning.
    public mutating func retry() {
        play = StagePlay(layout: layout, physics: physics)
        drag = .none
        fastForward = false
        pendingTickAttoseconds = 0
    }
}
