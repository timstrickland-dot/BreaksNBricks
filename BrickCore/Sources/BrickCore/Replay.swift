/// A recorded play: everything needed to play a stage again exactly.
///
/// From the design doc: a replay is the layout, the simulation version, a seed
/// and the list of aim indices. The layout is named here (stage name and
/// layout version) rather than copied. v1 has no gameplay randomness, so the
/// seed is carried for later features and doesn't affect a v1 play.
public struct Replay: Hashable, Sendable {
    public var stageName: String
    public var layoutVersion: Int
    public var simulationVersion: Int
    public var seed: UInt64
    /// One aim index per turn, in order.
    public var aims: [Int]

    public init(stageName: String, layoutVersion: Int, simulationVersion: Int = SimulationVersion.current,
                seed: UInt64 = 0, aims: [Int]) {
        self.stageName = stageName
        self.layoutVersion = layoutVersion
        self.simulationVersion = simulationVersion
        self.seed = seed
        self.aims = aims
    }

    public enum Problem: Error, Hashable, Sendable {
        case layoutVersionMismatch(replay: Int, layout: Int)
        case simulationVersionMismatch(replay: Int, current: Int)
        /// An aim outside the upward half, by its position in `aims` (from 0).
        case aimOutOfRange(turn: Int, aim: Int)
    }

    /// Plays the replay on `layout` until the stage ends or the aims run out.
    /// Each volley is advanced `ticksPerCall` ticks at a time; the result must
    /// not depend on it (fast-forward runs more ticks per call, never bigger ones).
    public func run(on layout: Layout, physics: BallPhysics = BallPhysics(), ticksPerCall: Int = .max)
        throws(Problem) -> ReplayResult {
        guard layout.layoutVersion == layoutVersion else {
            throw .layoutVersionMismatch(replay: layoutVersion, layout: layout.layoutVersion)
        }
        guard simulationVersion == SimulationVersion.current else {
            throw .simulationVersionMismatch(replay: simulationVersion, current: SimulationVersion.current)
        }
        if let bad = aims.enumerated().first(where: { !physics.table.aimRange.contains($0.element) }) {
            throw .aimOutOfRange(turn: bad.offset, aim: bad.element)
        }
        precondition(ticksPerCall > 0, "ticksPerCall must be positive")

        var play = StagePlay(layout: layout, physics: physics)
        var turns = 0
        for aim in aims where play.phase == .aiming {
            play.launch(aimIndex: aim)
            while play.phase == .volley { play.advance(ticks: ticksPerCall) }
            turns += 1
        }
        return ReplayResult(outcome: play.phase, turnsPlayed: turns, logEntries: play.log.count,
                            fingerprint: Fingerprint.of(play.log), lineCounter: play.lineCounter,
                            volleySize: play.volleySize, board: play.board)
    }
}

/// How a replay ended.
public struct ReplayResult: Hashable, Sendable {
    /// `.won` or `.lost`, or `.aiming` if the aims ran out first.
    public var outcome: StagePlay.Phase
    public var turnsPlayed: Int
    /// The number of entries in the play's event log.
    public var logEntries: Int
    /// The FNV-1a fingerprint of the event log's text form (`Fingerprint.of`).
    public var fingerprint: UInt64
    public var lineCounter: Int
    public var volleySize: Int
    public var board: Board
}

/// A stable 64-bit fingerprint of an event log.
///
/// Each event is written as one line of text by hand-coded rules
/// (`GameEvent.canonicalText`), never by Swift's `description`, which can
/// change between Swift versions. The lines, each ending in a newline, are
/// hashed with 64-bit FNV-1a over their UTF-8 bytes. Swift's own `Hasher`
/// can't be used: it is seeded randomly every time a program runs.
public enum Fingerprint {
    public static let offsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    public static let prime: UInt64 = 0x0000_0100_0000_01B3

    /// 64-bit FNV-1a of a string's UTF-8 bytes, continuing from `hash`.
    public static func fnv1a64<S: StringProtocol>(_ text: S, continuing hash: UInt64 = offsetBasis) -> UInt64 {
        var h = hash
        for byte in text.utf8 {
            h ^= UInt64(byte)
            h &*= prime
        }
        return h
    }

    /// The fingerprint of a whole log.
    public static func of(_ log: [GameEvent]) -> UInt64 {
        var h = offsetBasis
        for event in log {
            h = fnv1a64(event.canonicalText, continuing: h)
            h = fnv1a64("\n", continuing: h)
        }
        return h
    }

    /// A fingerprint written as 16 lowercase hex digits.
    public static func hex(_ value: UInt64) -> String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}

extension GameEvent {
    /// This event as one line of text, by fixed rules. Part of the replay
    /// fingerprint, so changing any of it changes every golden replay.
    public var canonicalText: String {
        switch self {
        case .volleyStarted(let turn, let aim, let direction, let x, let size):
            return "volley turn=\(turn) aim=\(aim) dir=\(direction) x=\(x) balls=\(size)"
        case .ballLaunched(let tick, let id):
            return "launch tick=\(tick) ball=\(id)"
        case .ball(.contact(let c)):
            let hit = c.brickHit.map(Self.code) ?? "-"
            return "contact tick=\(c.tick) sub=\(c.subtick) ball=\(c.ballID) at=\(c.position.x),\(c.position.y) "
                + "hit=\(hit) on=\(c.surfaces.map(Self.code).joined(separator: "|"))"
        case .ball(.board(let e)):
            return "board tick=\(e.tick) sub=\(e.subtick) ball=\(e.ballID) \(Self.code(e.kind))"
        case .turnResolved(let turn, let ticks, let r):
            let lostRings = r.ringsLostAtWarningRow.isEmpty ? "-" : r.ringsLostAtWarningRow.map(Self.code).joined(separator: "|")
            return "resolved turn=\(turn) ticks=\(ticks) rings=\(r.ringsCollected) won=\(Self.flag(r.won)) "
                + "descended=\(Self.flag(r.descended)) lostRings=\(lostRings) spawned=\(Self.flag(r.spawnedLine)) "
                + "lost=\(Self.flag(r.lost)) x=\(r.launchX)"
        }
    }

    static func code(_ p: CellPosition) -> String { "r\(p.row)c\(p.column)" }

    static func flag(_ b: Bool) -> String { b ? "1" : "0" }

    static func code(_ s: Surface) -> String {
        switch s {
        case .leftWall: "leftWall"
        case .rightWall: "rightWall"
        case .topWall: "topWall"
        case .floor: "floor"
        case .brickFace(let p, let face): "face:\(code(p)):\(code(face))"
        case .brickCorner(let p, let corner): "corner:\(code(p)):\(code(corner))"
        }
    }

    static func code(_ f: BrickFace) -> String {
        switch f {
        case .left: "left"
        case .right: "right"
        case .top: "top"
        case .bottom: "bottom"
        case .diagonal: "diagonal"
        }
    }

    static func code(_ c: CellCorner) -> String {
        switch c {
        case .bottomLeft: "bottomLeft"
        case .bottomRight: "bottomRight"
        case .topLeft: "topLeft"
        case .topRight: "topRight"
        }
    }

    static func code(_ k: BoardEvent.Kind) -> String {
        switch k {
        case .damaged(let p, let left): "damaged \(code(p)) left=\(left)"
        case .broken(let p): "broken \(code(p))"
        case .bombFired(let p): "fired \(code(p))"
        case .blasted(let p, let bomb): "blasted \(code(p)) by=\(code(bomb))"
        case .ringCollected(let p): "ring \(code(p))"
        }
    }
}
