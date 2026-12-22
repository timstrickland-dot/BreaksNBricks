import BrickCore
import StageBot

/// One candidate stage, played by the bot with every strategy (pipeline step
/// 4), and how well it fits its recipe.
public struct Evaluation: Hashable, Sendable {
    public var recipe: Recipe
    public var seed: UInt64
    public var layout: Layout
    /// Random-angle runs, one per seed 1 to `randomRuns`.
    public var random: [BotRun]
    public var greedy: BotRun
    public var ringSeeking: BotRun

    /// Lower is better. See `Ranking`.
    public var penalty: Int { Ranking.penalty(self) }
    public var reason: String { Ranking.reason(self) }

    public var randomWins: Int { random.filter(\.won).count }
}

/// Settings for evaluating candidates.
public struct EvaluationSettings: Hashable, Sendable {
    public var bot: BotSettings
    public var randomRuns: Int

    public init(bot: BotSettings = BotSettings(), randomRuns: Int = 5) {
        self.bot = bot
        self.randomRuns = randomRuns
    }
}

public enum Evaluator {
    /// Plays one candidate with every strategy.
    public static func evaluate(_ recipe: Recipe, seed: UInt64, settings: EvaluationSettings) -> Evaluation {
        let layout = LineBuilder.layout(for: recipe, seed: seed)
        let random = (1...max(settings.randomRuns, 1)).map {
            Bot.play(layout, strategy: .random, seed: UInt64($0), settings: settings.bot)
        }
        return Evaluation(recipe: recipe, seed: seed, layout: layout, random: random,
                          greedy: Bot.play(layout, strategy: .greedy, settings: settings.bot),
                          ringSeeking: Bot.play(layout, strategy: .ringSeeking, settings: settings.bot))
    }

    /// Evaluates many candidates, up to `maximumConcurrent` at a time, and
    /// returns them in the order given. Each candidate is a pure computation,
    /// so the results are the same however many run at once.
    public static func evaluate(_ jobs: [(recipe: Recipe, seed: UInt64)], settings: EvaluationSettings,
                                maximumConcurrent: Int) async -> [Evaluation] {
        precondition(maximumConcurrent >= 1, "maximumConcurrent must be at least 1")
        var results = [Evaluation?](repeating: nil, count: jobs.count)
        await withTaskGroup(of: (Int, Evaluation).self) { group in
            var next = 0
            func start() {
                let i = next
                next += 1
                let job = jobs[i]
                group.addTask { (i, evaluate(job.recipe, seed: job.seed, settings: settings)) }
            }
            while next < jobs.count && next < maximumConcurrent { start() }
            while let (i, evaluation) = await group.next() {
                results[i] = evaluation
                if next < jobs.count { start() }
            }
        }
        return results.map { $0! }
    }
}

/// How candidates are ranked, so only the best two per stage reach review
/// Lower penalty is better:
/// - 100 if the greedy bot can't win (a stage the best strategy loses is too hard);
/// - 10 for every row the greedy run's closest approach is outside the
///   recipe's target range (too easy or too hard);
/// - 5 for every random run's win outside the recipe's target range;
/// - 5 if the ring-seeking bot loses;
/// - 1 for every cleanup turn beyond 5 (a long, dull finish).
/// Ties go to the lower seed.
public enum Ranking {
    static func outside(_ value: Int, _ target: [Int]) -> Int {
        value < target[0] ? target[0] - value : value > target[1] ? value - target[1] : 0
    }

    public static func penalty(_ e: Evaluation) -> Int {
        (e.greedy.won ? 0 : 100)
            + 10 * outside(e.greedy.closestApproach, e.recipe.targetClosestApproach)
            + 5 * outside(e.randomWins, e.recipe.targetRandomWins)
            + (e.ringSeeking.won ? 0 : 5)
            + max(0, e.greedy.cleanupTurns - 5)
    }

    /// One short line, readable on a phone.
    public static func reason(_ e: Evaluation) -> String {
        let t = e.recipe.targetClosestApproach, w = e.recipe.targetRandomWins
        let greedy = e.greedy.won ? "greedy wins, closest \(e.greedy.closestApproach) rows (target \(t[0]) to \(t[1]))" : "greedy loses"
        return "\(greedy); random wins \(e.randomWins) of \(e.random.count) (target \(w[0]) to \(w[1])); "
            + "ring-seeking \(e.ringSeeking.won ? "wins" : "loses"); \(e.greedy.cleanupTurns) cleanup turns"
    }

    /// Candidates of one stage, best first.
    public static func ranked(_ evaluations: [Evaluation]) -> [Evaluation] {
        evaluations.sorted { $0.penalty != $1.penalty ? $0.penalty < $1.penalty : $0.seed < $1.seed }
    }
}
