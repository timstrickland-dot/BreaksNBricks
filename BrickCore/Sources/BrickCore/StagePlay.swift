/// Where the launcher goes after a volley.
public enum LaunchPointPolicy: Hashable, Sendable {
    /// The default: where the first ball landed. If several land in the same
    /// tick, the earliest launched counts.
    case firstBallToLand
    /// Always the center of the floor. For tests.
    case fixedCenter
}

/// What the end of one turn did, in the order the turn resolved it.
public struct TurnResolution: Hashable, Sendable {
    /// Rings taken during the volley, each adding 1 to the next volley.
    public var ringsCollected: Int
    public var won: Bool
    /// Whether the board moved down (false only on a win).
    public var descended: Bool
    /// Rings removed, with no effect, because they reached the warning row.
    public var ringsLostAtWarningRow: [CellPosition]
    /// Whether a new line came in at the top.
    public var spawnedLine: Bool
    public var lost: Bool
    /// Where the launcher sits for the next turn.
    public var launchX: Int64
}

/// One play-through of a stage: the board, the line counter, the volley sizes
/// and the launcher, turn by turn.
///
/// A turn: `launch(aimIndex:)` starts the volley, then `advance(ticks:)` runs
/// it. Balls launch one after another from the launch point, `launchSpacingTicks`
/// apart, and every tick each ball in play moves in launch order. When the last
/// ball lands the turn resolves, in the design doc's order:
/// 1. the rings taken become part of the next volley;
/// 2. win if the line counter is 0 and no bricks remain;
/// 3. otherwise the board descends one row (rings reaching the warning row are
///    removed), and if the counter is above 0 the next line spawns into the top
///    playable row and the counter goes down by 1;
/// 4. lose if a brick is in the warning row;
/// 5. the launcher moves (see `LaunchPointPolicy`), clamped between the walls.
/// Win is checked before descent and bricks only move here, so a turn can't
/// both win and lose.
public struct StagePlay: Equatable, Sendable {
    public enum Phase: Hashable, Sendable {
        case aiming
        case volley
        case won
        case lost
    }

    public let layout: Layout
    public let physics: BallPhysics
    public let launchPolicy: LaunchPointPolicy

    public private(set) var board: Board
    public private(set) var phase: Phase
    /// Lines not yet spawned. Never below 0.
    public private(set) var lineCounter: Int
    /// The current turn, from 1.
    public private(set) var turn: Int
    /// Balls in this turn's volley (or the next volley's, while aiming).
    public private(set) var volleySize: Int
    /// What the next volley will be: this volley plus the rings taken so far.
    /// Updates live during a volley.
    public private(set) var nextVolleySize: Int
    /// The launcher's x position on the floor.
    public private(set) var launchX: Int64

    /// The aim index the player chose for this volley (what a replay stores).
    public private(set) var aimIndex: Int?
    /// Ticks run so far in this volley.
    public private(set) var volleyTick: Int
    /// Balls launched so far this volley, in launch order.
    public private(set) var balls: [Ball]
    /// Everything that happened to the board this volley, in order.
    public private(set) var events: [BoardEvent]
    /// The end of the last completed turn.
    public private(set) var lastResolution: TurnResolution?
    /// Everything that has happened in this play, from the first launch, in order.
    public private(set) var log: [GameEvent]

    /// The first ball to land this volley.
    private var firstLanding: Landing?

    struct Landing: Equatable, Sendable {
        var tick: Int
        var ballID: Int
        var x: Int64
    }

    public init(layout: Layout, physics: BallPhysics = BallPhysics(), launchPolicy: LaunchPointPolicy = .firstBallToLand) {
        self.layout = layout
        self.physics = physics
        self.launchPolicy = launchPolicy
        board = Board(layout: layout, constants: physics.constants)
        phase = .aiming
        lineCounter = layout.initialLineCounter
        turn = 1
        volleySize = layout.startingVolley
        nextVolleySize = layout.startingVolley
        launchX = board.width / 2
        aimIndex = nil
        volleyTick = 0
        balls = []
        events = []
        lastResolution = nil
        log = []
    }

    /// This volley's direction: the aim after the anti-stall rule at launch.
    public var launchDirection: Int? {
        aimIndex.map { physics.table.applyingAntiStall($0, minimumSteps: physics.constants.minimumAngleSteps, atLaunch: true) }
    }

    /// The volley size every turn of this stage started from.
    public var startingVolley: Int { layout.startingVolley }

    /// Balls still to launch this volley.
    public var ballsWaiting: Int { phase == .volley ? volleySize - balls.count : 0 }

    /// Balls in the air right now.
    public var ballsInPlay: Int { balls.filter(\.inPlay).count }

    /// Starts this turn's volley.
    public mutating func launch(aimIndex: Int) {
        precondition(phase == .aiming, "can only launch while aiming, not during \(phase)")
        precondition(physics.table.aimRange.contains(aimIndex), "aim index \(aimIndex) is outside the upward half")
        phase = .volley
        self.aimIndex = aimIndex
        volleyTick = 0
        balls = []
        events = []
        firstLanding = nil
        nextVolleySize = volleySize
        log.append(.volleyStarted(turn: turn, aimIndex: aimIndex, direction: launchDirection!, launchX: launchX,
                                  volleySize: volleySize))
    }

    /// Runs up to `ticks` ticks of the volley. Stops early when the last ball
    /// lands, after resolving the turn. Returns the ticks actually run.
    @discardableResult
    public mutating func advance(ticks: Int) -> Int {
        precondition(ticks >= 0, "can't run a negative number of ticks")
        var ran = 0
        while ran < ticks && phase == .volley {
            runOneTick()
            ran += 1
        }
        return ran
    }

    /// Runs the volley until the turn resolves. Returns the ticks it took.
    @discardableResult
    public mutating func finishVolley() -> Int {
        var ran = 0
        while phase == .volley {
            runOneTick()
            ran += 1
        }
        return ran
    }

    private mutating func runOneTick() {
        let tick = volleyTick
        let spacing = physics.constants.launchSpacingTicks
        if balls.count < volleySize && tick == balls.count * spacing {
            balls.append(physics.launchedBall(id: balls.count, x: launchX, aimIndex: aimIndex!, board: board))
            log.append(.ballLaunched(tick: tick, ballID: balls.count - 1))
        }

        var happened: [BallEvent] = []
        for i in balls.indices where balls[i].inPlay {
            happened.removeAll(keepingCapacity: true)
            physics.advance(&balls[i], tick: tick, board: &board, applyEffects: true, log: &happened)
            for entry in happened {
                log.append(.ball(entry))
                if case .board(let event) = entry {
                    events.append(event)
                    if case .ringCollected = event.kind { nextVolleySize += 1 }
                }
            }
            if !balls[i].inPlay && firstLanding == nil {
                // Balls move in launch order, so the first to land in a tick is
                // the earliest launched of those landing in it.
                firstLanding = Landing(tick: tick, ballID: balls[i].id, x: balls[i].position.x)
            }
        }
        volleyTick += 1

        if balls.count == volleySize && !balls.contains(where: \.inPlay) {
            resolveTurn()
        }
    }

    private mutating func resolveTurn() {
        // 1. Ring bonus.
        let rings = nextVolleySize - volleySize
        volleySize = nextVolleySize

        var resolution = TurnResolution(ringsCollected: rings, won: false, descended: false,
                                        ringsLostAtWarningRow: [], spawnedLine: false, lost: false, launchX: launchX)
        // 2. Win.
        if lineCounter == 0 && !board.hasBricks {
            resolution.won = true
            phase = .won
        } else {
            // 3. Descend, then spawn.
            resolution.descended = true
            resolution.ringsLostAtWarningRow = board.descend()
            if lineCounter > 0 {
                let line = layout.lineSequence[layout.initialLineCounter - lineCounter]
                board.place(line, inRow: Board.topPlayableRow)
                lineCounter -= 1
                resolution.spawnedLine = true
            }
            // 4. Lose.
            if board.brickInWarningRow {
                resolution.lost = true
                phase = .lost
            } else {
                phase = .aiming
            }
        }

        // 5. Move the launcher.
        let r = physics.constants.ballRadius
        switch launchPolicy {
        case .firstBallToLand:
            if let landing = firstLanding { launchX = min(max(landing.x, r), board.width - r) }
        case .fixedCenter:
            launchX = board.width / 2
        }
        resolution.launchX = launchX

        lastResolution = resolution
        log.append(.turnResolved(turn: turn, ticks: volleyTick, resolution))
        aimIndex = nil
        if phase == .aiming { turn += 1 }
    }

    /// Everything that decides what happens next. (`BallPhysics` holds the aim
    /// table, which is fixed by the constants, so the constants stand in for it.)
    public static func == (a: StagePlay, b: StagePlay) -> Bool {
        a.layout == b.layout && a.launchPolicy == b.launchPolicy && a.physics.constants == b.physics.constants
            && a.board == b.board && a.phase == b.phase && a.lineCounter == b.lineCounter && a.turn == b.turn
            && a.volleySize == b.volleySize && a.nextVolleySize == b.nextVolleySize && a.launchX == b.launchX
            && a.aimIndex == b.aimIndex && a.volleyTick == b.volleyTick && a.balls == b.balls
            && a.events == b.events && a.lastResolution == b.lastResolution && a.firstLanding == b.firstLanding
            && a.log == b.log
    }
}

/// One entry in a play's event log.
///
/// The log is the full record of a play: every launch, every contact, everything
/// that happened to the board, and how each turn ended, in the order it
/// happened. Advancing a volley in different batch sizes (fast-forward) must
/// produce exactly the same log.
public enum GameEvent: Hashable, Sendable {
    /// A volley began: the player's aim, the direction after the anti-stall
    /// rule, the launcher's position and the number of balls.
    case volleyStarted(turn: Int, aimIndex: Int, direction: Int, launchX: Int64, volleySize: Int)
    /// A ball left the launcher on this tick of the volley.
    case ballLaunched(tick: Int, ballID: Int)
    /// A contact or a board event from a ball's movement.
    case ball(BallEvent)
    /// The turn ended after this many ticks.
    case turnResolved(turn: Int, ticks: Int, TurnResolution)
}
