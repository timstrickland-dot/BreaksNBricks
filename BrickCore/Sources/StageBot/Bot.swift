import BrickCore

/// A way of choosing aims, from the design doc's stage pipeline.
public enum BotStrategy: String, Hashable, Sendable, CaseIterable {
    /// A random aim each turn, from a seeded generator.
    case random
    /// The aim dealing the most total damage in a full simulated volley; ties
    /// go to the lower aim index.
    case greedy
    /// The aim taking the most rings in a full simulated volley; ties go to the
    /// most damage, then the lower aim index.
    case ringSeeking
}

/// How the bot plays.
public struct BotSettings: Hashable, Sendable {
    /// Greedy and ring-seeking try every `searchStep`-th aim (4 means 1 degree
    /// apart, 181 aims). 1 is the full search. Tunable.
    public var searchStep: Int
    /// The aims every strategy chooses from: the whole upward half by default.
    /// Nearly flat aims make long volleys (the ball zigzags at the 2 degree
    /// minimum angle), so tests narrow this to stay quick.
    public var aims: ClosedRange<Int>
    /// A safety limit; a stage always ends long before it.
    public var maximumTurns: Int

    public init(searchStep: Int = 4, aims: ClosedRange<Int> = AimTable.standard.aimRange, maximumTurns: Int = 500) {
        precondition(searchStep >= 1, "searchStep must be at least 1")
        self.searchStep = searchStep
        self.aims = aims
        self.maximumTurns = maximumTurns
    }
}

/// One bot play of a stage, with the design doc's metrics.
///
/// The metrics are a starting set and must stay easy to change (design doc);
/// they are all computed in `BotRun.init(play:...)` below.
public struct BotRun: Hashable, Sendable {
    public var strategy: BotStrategy
    /// The random strategy's seed (0 for the others).
    public var seed: UInt64
    public var won: Bool
    public var turns: Int
    /// The aim of every turn: with the stage, this run is a replay.
    public var aims: [Int]
    /// Closest approach: the fewest empty rows ever left between the lowest
    /// brick and the warning row, checked at the start and after every turn.
    /// Lower means more danger; 0 means a brick reached the warning row.
    public var closestApproach: Int
    /// Turns that ended with a brick within 2 rows of the warning row.
    public var turnsInDanger: Int
    /// Turns played after the line counter reached 0 (clearing what's left).
    public var cleanupTurns: Int
    public var ringsCollected: Int
    /// Shown separately, as the doc asks.
    public var totalLines: Int
    public var initialLineCounter: Int
}

/// Plays stages to the end with a strategy.
public enum Bot {
    /// Plays `layout` to a win or a loss.
    public static func play(_ layout: Layout, strategy: BotStrategy, seed: UInt64 = 0,
                            settings: BotSettings = BotSettings(), physics: BallPhysics = BallPhysics()) -> BotRun {
        var play = StagePlay(layout: layout, physics: physics)
        var random = SeededGenerator(seed: seed)
        var aims: [Int] = []
        var closest = rowsLeft(play.board) ?? Int.max
        var inDanger = 0
        var cleanup = 0
        var rings = 0

        while play.phase == .aiming && aims.count < settings.maximumTurns {
            let aim: Int
            switch strategy {
            case .random: aim = random.next(in: settings.aims)
            case .greedy: aim = best(play, settings) { ($0.damage, 0) }
            case .ringSeeking: aim = best(play, settings) { ($0.rings, $0.damage) }
            }
            if play.lineCounter == 0 { cleanup += 1 }
            play.launch(aimIndex: aim)
            play.finishVolley()
            aims.append(aim)
            rings += play.lastResolution?.ringsCollected ?? 0

            let left = play.phase == .lost ? 0 : rowsLeft(play.board)
            if let left {
                closest = min(closest, left)
                if left <= 2 { inDanger += 1 }
            }
        }
        return BotRun(strategy: strategy, seed: strategy == .random ? seed : 0, won: play.phase == .won,
                      turns: aims.count, aims: aims, closestApproach: closest == Int.max ? play.board.rows : closest,
                      turnsInDanger: inDanger, cleanupTurns: cleanup, ringsCollected: rings,
                      totalLines: layout.totalLines, initialLineCounter: layout.initialLineCounter)
    }

    /// Empty rows between the lowest brick and the warning row, or nil with no bricks.
    static func rowsLeft(_ board: Board) -> Int? {
        guard let lowest = board.brickPositions.map(\.row).max() else { return nil }
        return board.warningRow - lowest - 1
    }

    /// What one simulated volley would do.
    struct Outcome {
        var damage: Int
        var rings: Int
    }

    /// The aim with the highest score among every `searchStep`-th aim, ties to
    /// the lower index. Each candidate aim plays a full volley on a copy.
    static func best(_ play: StagePlay, _ settings: BotSettings, score: (Outcome) -> (Int, Int)) -> Int {
        var bestAim = 0
        var bestScore: (Int, Int)?
        for aim in stride(from: settings.aims.lowerBound, through: settings.aims.upperBound, by: settings.searchStep) {
            let s = score(simulate(play, aim: aim))
            if bestScore == nil || s > bestScore! {
                bestScore = s
                bestAim = aim
            }
        }
        return bestAim
    }

    /// Total damage and rings taken by one volley at `aim`. Damage counts one
    /// per hit, plus the health a blast removes outright (the brick's health at
    /// the moment of the blast, after any hits earlier in the volley).
    static func simulate(_ play: StagePlay, aim: Int) -> Outcome {
        var trial = play
        let before = trial.board
        trial.launch(aimIndex: aim)
        trial.finishVolley()
        var damage = 0
        var rings = 0
        var hitSoFar: [CellPosition: Int] = [:] // health left after hits this volley (lookups only)
        for event in trial.events {
            switch event.kind {
            case .damaged(let p, let left):
                damage += 1
                hitSoFar[p] = left
            case .broken(let p):
                damage += 1
                hitSoFar[p] = 0
            case .blasted(let p, _):
                if let left = hitSoFar[p] {
                    damage += left
                } else if case .brick(let b) = before[p] {
                    damage += b.health
                }
            case .ringCollected: rings += 1
            case .bombFired: break
            }
        }
        return Outcome(damage: damage, rings: rings)
    }
}
