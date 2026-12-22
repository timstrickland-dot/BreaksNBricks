import BrickCore
import Foundation
import StageBot
import StageFiles

/// Writing the generator's results: the top candidates per stage as stage
/// files for review, a short report readable on a phone, and a CSV of every
/// candidate for later analysis.
public enum Output {
    /// How many candidates per stage reach review.
    public static let picksPerStage = 2

    /// A stage and seed kept before the generator changed.
    /// The tool makes sure it is among the picks, and the report marks it.
    public struct EarlierKeep: Hashable, Sendable {
        public var stage: Int
        public var seed: UInt64
        public init(stage: Int, seed: UInt64) {
            self.stage = stage
            self.seed = seed
        }
    }

    /// Makes sure each earlier keep is among its stage's picks: if the bot
    /// ranked it lower, it takes the last pick's place. The rest keeps its order.
    public static func pinning(_ earlierKeeps: Set<EarlierKeep>, in ranked: [[Evaluation]]) -> [[Evaluation]] {
        ranked.map { stage in
            var stage = stage
            guard let stageNumber = stage.first?.recipe.stage else { return stage }
            let keeps = stage.indices.filter { earlierKeeps.contains(EarlierKeep(stage: stageNumber, seed: stage[$0].seed)) }
            for index in keeps where index >= picksPerStage {
                let evaluation = stage.remove(at: index)
                stage.insert(evaluation, at: picksPerStage - 1)
            }
            return stage
        }
    }

    /// A candidate's name (see `CandidateName`, shared with the app).
    public static func candidateName(stage: Int, pick: Int, seed: UInt64) -> String {
        CandidateName(stage: stage, pick: pick, seed: seed).text
    }

    /// The top picks of each stage, as stage files.
    public static func candidateFiles(_ ranked: [[Evaluation]]) -> [(name: String, text: String)] {
        ranked.flatMap { stage in
            stage.prefix(picksPerStage).enumerated().map { i, e in
                let name = candidateName(stage: e.recipe.stage, pick: i + 1, seed: e.seed)
                return (name, StageFile.encode(StageFileContents(name: name, layout: e.layout)))
            }
        }
    }

    /// The review report: per stage, the two picks with why they rank where
    /// they do. Short lines, so it reads on a phone.
    public static func report(_ ranked: [[Evaluation]], settings: EvaluationSettings,
                              earlierKeeps: Set<EarlierKeep> = []) -> String {
        var out = """
        # Candidate stages

        Two picks per stage, best first, chosen by the bot from \(ranked.first?.count ?? 0) candidates each. \
        For stops 1 to 3 you can accept pick 1 without playing it ("Accept top picks for 1 to 3" in the app).

        Ranking: the greedy bot must win; its closest approach (rows left above the warning row, lower means \
        more danger) and the number of random runs that win should be in the stage's target ranges; the \
        ring-seeking bot should win; and cleanup after the last line should be short. Lower penalty ranks higher.

        Bot settings: greedy and ring-seeking try every \(settings.bot.searchStep)th aim; \
        \(settings.randomRuns) random runs per candidate.

        """
        for stage in ranked {
            guard let first = stage.first else { continue }
            let r = first.recipe
            out += "\n## \(r.stage) St (line \(r.subwayLine))\n\n"
            out += "\(r.totalLines) lines, health \(r.health[0]) to \(r.health[1]); targets: closest \(r.targetClosestApproach[0]) to "
                + "\(r.targetClosestApproach[1]) rows, random wins \(r.targetRandomWins[0]) to \(r.targetRandomWins[1]).\n\n"
            for (i, e) in stage.prefix(picksPerStage).enumerated() {
                out += "\(i + 1). **\(candidateName(stage: r.stage, pick: i + 1, seed: e.seed))**, penalty \(e.penalty): \(e.reason)."
                if earlierKeeps.contains(EarlierKeep(stage: r.stage, seed: e.seed)) { out += " Earlier keep." }
                out += "\n"
            }
            let rest = stage.dropFirst(picksPerStage).map { "seed \($0.seed) (\($0.penalty))" }
            if !rest.isEmpty { out += "\nNot shown: \(rest.joined(separator: ", ")).\n" }
        }
        return out
    }

    /// Every candidate and its metrics, one row each.
    public static func csv(_ ranked: [[Evaluation]]) -> String {
        var rows = ["stage,seed,rank,penalty,total_lines,greedy_won,greedy_turns,greedy_closest,greedy_danger_turns,"
            + "greedy_cleanup,ring_won,ring_closest,random_wins,random_runs,random_best_closest,random_worst_closest,rings_greedy"]
        for stage in ranked {
            for (rank, e) in stage.enumerated() {
                let closest = e.random.map(\.closestApproach)
                rows.append([
                    "\(e.recipe.stage)", "\(e.seed)", "\(rank + 1)", "\(e.penalty)", "\(e.layout.totalLines)",
                    e.greedy.won ? "1" : "0", "\(e.greedy.turns)", "\(e.greedy.closestApproach)", "\(e.greedy.turnsInDanger)",
                    "\(e.greedy.cleanupTurns)", e.ringSeeking.won ? "1" : "0", "\(e.ringSeeking.closestApproach)",
                    "\(e.randomWins)", "\(e.random.count)", "\(closest.max() ?? 0)", "\(closest.min() ?? 0)",
                    "\(e.greedy.ringsCollected)",
                ].joined(separator: ","))
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }
}
