import Testing
@testable import BrickCore
@testable import StageBot

/// The bot is tested with a coarse search (every 60th aim from 120 to 600,
/// 9 aims, none nearly flat) so debug test runs stay quick; the real search
/// step and range are settings.
@Suite struct BotTests {
    let coarse = BotSettings(searchStep: 60, aims: 120...600)
    let empty: Line = Array(repeating: .empty, count: 9)
    func line(_ cells: [Int: Cell]) -> Line { (1...9).map { cells[$0] ?? .empty } }
    func plain(_ h: Int) -> Cell { .brick(Brick(.plain, health: h)) }

    /// Easy enough to win: a few weak bricks, two lines to come.
    var easy: Layout {
        Layout(startingLines: [line([2: plain(8), 5: .ring, 8: plain(8)]), line([4: plain(12), 6: plain(12)])],
               lineSequence: [line([1: plain(6), 9: plain(6)]), empty])
    }

    /// Too tough to win: it loses when the bottom line reaches the warning row.
    var hopeless: Layout {
        Layout(startingLines: Array(repeating: empty, count: 5) + [line([1: plain(5_000), 9: plain(5_000)])],
               lineSequence: [empty, empty, empty, empty, empty])
    }

    @Test(arguments: BotStrategy.allCases)
    func everyStrategyPlaysToAnEndAndItsAimsReplayExactly(strategy: BotStrategy) throws {
        let run = Bot.play(easy, strategy: strategy, seed: 3, settings: coarse)
        #expect(run.turns == run.aims.count && run.turns > 0)
        // The run's aims are a replay that gives the same result.
        let replay = try Replay(stageName: "easy", layoutVersion: 1, aims: run.aims).run(on: easy)
        #expect(replay.outcome == (run.won ? .won : .lost))
        #expect(replay.turnsPlayed == run.turns)
    }

    @Test func runsAreDeterministic() {
        for strategy in BotStrategy.allCases {
            #expect(Bot.play(easy, strategy: strategy, seed: 9, settings: coarse) ==
                    Bot.play(easy, strategy: strategy, seed: 9, settings: coarse), "\(strategy)")
        }
        #expect(Bot.play(hopeless, strategy: .random, seed: 1, settings: coarse).aims !=
                Bot.play(hopeless, strategy: .random, seed: 2, settings: coarse).aims)
        #expect(Bot.play(hopeless, strategy: .random, seed: 1, settings: coarse).aims.allSatisfy { (120...600).contains($0) })
    }

    @Test func greedyPicksTheMostDamagingSearchedAimTiesToTheLowerIndex() {
        let play = StagePlay(layout: easy)
        let aim = Bot.best(play, coarse) { ($0.damage, 0) }
        let damages = stride(from: 120, through: 600, by: 60).map { ($0, Bot.simulate(play, aim: $0).damage) }
        let top = damages.map(\.1).max()!
        #expect(aim == damages.first { $0.1 == top }!.0)
    }

    @Test func ringSeekingTakesARingWhenItCan() {
        let play = StagePlay(layout: easy)
        let aim = Bot.best(play, coarse) { ($0.rings, $0.damage) }
        #expect(Bot.simulate(play, aim: aim).rings == 1)
    }

    @Test func damageCountsHitsAndWhatABlastRemoves() {
        // Straight up into a 1-health row bomb that blasts a 40-health brick:
        // the hit that breaks the bomb, then the brick's 40 removed outright,
        // then the later balls hitting nothing (the row is gone).
        let layout = Layout(startingLines: [line([5: .brick(Brick(.bomb(.row), health: 1)), 1: plain(40)])], lineSequence: [empty])
        let outcome = Bot.simulate(StagePlay(layout: layout), aim: 360)
        #expect(outcome.damage == 1 + 40)
    }

    @Test func metricsOfALostStage() {
        let run = Bot.play(hopeless, strategy: .random, seed: 5, settings: coarse)
        #expect(!run.won)
        #expect(run.closestApproach == 0) // a brick reached the warning row
        #expect(run.turnsInDanger >= 3)   // 2, 1 and 0 rows left on the way down
        #expect(run.totalLines == 11 && run.initialLineCounter == 5)
    }

    @Test func metricsOfAWonStage() {
        let run = Bot.play(easy, strategy: .greedy, settings: coarse)
        #expect(run.won)
        #expect(run.closestApproach >= 3)
        #expect(run.cleanupTurns >= 1) // at least the turn that cleared the last brick
        #expect(run.turnsInDanger == 0)
    }
}
