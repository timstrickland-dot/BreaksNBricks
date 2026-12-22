import Testing
@testable import BrickCore
@testable import StageBot
@testable import StageFiles
@testable import StageGenerator

@Suite struct LineBuilderTests {
    let book = try! RecipeBook.load(Paths.recipes)

    @Test func theSameRecipeAndSeedGiveTheSameStage() {
        let r = book.recipe(for: 8)!
        #expect(LineBuilder.layout(for: r, seed: 7) == LineBuilder.layout(for: r, seed: 7))
        #expect(LineBuilder.layout(for: r, seed: 7) != LineBuilder.layout(for: r, seed: 8))
        // Seed 1 differs between stages with the same settings.
        #expect(LineBuilder.layout(for: book.recipe(for: 1)!, seed: 1).startingLines !=
                LineBuilder.layout(for: book.recipe(for: 2)!, seed: 1).startingLines)
    }

    @Test func everyRecipeBuildsStagesThatPassTheRuleChecks() {
        for recipe in book.recipes {
            for seed in UInt64(1)...20 {
                let layout = LineBuilder.layout(for: recipe, seed: seed)
                #expect(LineBuilder.problems(layout, recipe: recipe).isEmpty, "stage \(recipe.stage) seed \(seed)")
                #expect(layout.startingLines.count == recipe.startingLines)
                #expect(layout.totalLines == recipe.totalLines)
            }
        }
    }

    @Test func stagesUseOnlyWhatTheirRecipeAllows() {
        func kinds(_ stage: Int) -> [BrickKind] {
            (1...10).flatMap { seed in
                let l = LineBuilder.layout(for: book.recipe(for: stage)!, seed: UInt64(seed))
                return (l.startingLines + l.lineSequence).joined().compactMap { if case .brick(let b) = $0 { b.kind } else { nil } }
            }
        }
        #expect(kinds(3).allSatisfy { $0 == .plain })
        #expect(kinds(5).contains { if case .triangle = $0 { true } else { false } })
        #expect(!kinds(5).contains { if case .bomb = $0 { true } else { false } })
        let late = kinds(10)
        #expect(late.contains { if case .bomb = $0 { true } else { false } })
        // Stop 7 allows only row and column bombs.
        #expect(kinds(7).allSatisfy { if case .bomb(let s) = $0 { s == .row || s == .column } else { true } })
    }

    @Test func theBoardNeverHoldsMoreThanSixRings() {
        // Walk the real board through every turn, with the
        // bricks taken out so lines can reach the warning row, and count.
        for recipe in book.recipes {
            for seed in UInt64(1)...20 {
                var layout = LineBuilder.layout(for: recipe, seed: seed)
                func ringsOnly(_ line: Line) -> Line { line.map { $0 == .ring ? .ring : .empty } }
                layout.startingLines = layout.startingLines.map(ringsOnly)
                layout.lineSequence = layout.lineSequence.map(ringsOnly)
                var board = Board(layout: layout, constants: .v1)
                func rings() -> Int {
                    (1...board.rows).flatMap { r in (1...board.columns).map { board[r, $0] } }.filter { $0 == .ring }.count
                }
                var most = rings()
                for line in layout.lineSequence + Array(repeating: Array(repeating: .empty, count: 9), count: 9) {
                    _ = board.descend()
                    board.place(line, inRow: Board.topPlayableRow)
                    most = max(most, rings())
                }
                #expect(most <= LineBuilder.maxRingsOnBoard, "stage \(recipe.stage) seed \(seed): \(most) rings")
            }
        }
    }

    @Test func theRingCapOnlyRemovesRings() {
        // Nine lines with a brick and two rings each: 18 rings that could
        // share the board, trimmed to 6, the bricks untouched.
        let line: Line = [.brick(Brick(.plain, health: 5)), .ring, .ring] + Array(repeating: .empty, count: 6)
        var layout = Layout(startingLines: Array(repeating: line, count: 3), lineSequence: Array(repeating: line, count: 6))
        LineBuilder.capRings(&layout, seed: 1)
        let all = layout.startingLines + layout.lineSequence
        #expect(all.map(LineBuilder.ringCount).reduce(0, +) == 6)
        #expect(all.allSatisfy { $0[0] == line[0] && $0.dropFirst(3) == line.dropFirst(3) })
        // The starting lines fill up first: they reach the board first.
        #expect(layout.startingLines.map(LineBuilder.ringCount) == [2, 2, 2])
    }

    @Test func someLinesAreMirrored() {
        let l = LineBuilder.layout(for: book.recipe(for: 9)!, seed: 3)
        let lines = l.startingLines + l.lineSequence
        let mirrored = lines.filter { line in
            (0..<4).allSatisfy { i in
                switch (line[i], line[8 - i]) {
                case (.brick(let a), .brick(let b)): a.health == b.health
                case (.brick, _), (_, .brick): false
                default: true
                }
            } && line.contains { if case .brick = $0 { true } else { false } }
        }
        #expect(!mirrored.isEmpty)
    }

    @Test func theRuleChecksCatchBadStages() {
        let r = book.recipe(for: 9)!
        let full: Line = Array(repeating: .brick(Brick(.plain, health: 60)), count: 9)
        let twoBombs: Line = [.brick(Brick(.bomb(.row), health: 60)), .brick(Brick(.bomb(.row), health: 60))]
            + Array(repeating: .empty, count: 7)
        let tooTough: Line = [.brick(Brick(.plain, health: 9_999))] + Array(repeating: .empty, count: 8)
        var layout = LineBuilder.layout(for: r, seed: 1)
        layout.startingLines[0] = full
        layout.startingLines[1] = twoBombs
        layout.lineSequence[0] = tooTough
        let problems = LineBuilder.problems(layout, recipe: r)
        #expect(problems.contains("line 1 has no gap"))
        #expect(problems.contains("line 2 has 2 bombs"))
        #expect(problems.contains { $0.hasPrefix("line 7 has health 9999") })
    }

    @Test func theRuleChecksCatchTooManyRings() {
        let r = book.recipe(for: 1)!
        var layout = LineBuilder.layout(for: r, seed: 1)
        layout.startingLines[0] = [.brick(Brick(.plain, health: 10))] + Array(repeating: .ring, count: 7) + [.empty]
        #expect(LineBuilder.problems(layout, recipe: r).contains { $0.contains("rings on the board") && $0.hasSuffix("(cap 6)") })
    }
}

@Suite struct EvaluationTests {
    /// A tiny recipe and a coarse bot, so debug test runs stay quick.
    let tiny = Recipe(stage: 1, subwayLine: 1, startingLines: 2, totalLines: 3, bricksPerLine: [1, 2], health: [3, 6],
                      ringsPerLine: [0, 1], trianglePercent: 30, bombPercent: 10, bombShapes: ["row"],
                      targetClosestApproach: [4, 8], targetRandomWins: [0, 2])
    let quick = EvaluationSettings(bot: BotSettings(searchStep: 120, aims: 120...600), randomRuns: 2)

    @Test func resultsDoNotDependOnHowManyRunAtOnce() async {
        // Candidates run in parallel, and each one's results
        // must be identical however many run at once.
        let jobs = (UInt64(1)...4).map { (recipe: tiny, seed: $0) }
        let oneAtATime = await Evaluator.evaluate(jobs, settings: quick, maximumConcurrent: 1)
        let allAtOnce = await Evaluator.evaluate(jobs, settings: quick, maximumConcurrent: 4)
        #expect(oneAtATime == allAtOnce)
        #expect(allAtOnce.map(\.seed) == [1, 2, 3, 4])
    }

    @Test func aCandidateIsPlayedByEveryStrategy() {
        let e = Evaluator.evaluate(tiny, seed: 2, settings: quick)
        #expect(e.random.count == 2)
        #expect(e.random.map(\.seed) == [1, 2])
        #expect(e.greedy.strategy == .greedy && e.ringSeeking.strategy == .ringSeeking)
        #expect(e.layout == LineBuilder.layout(for: tiny, seed: 2))
    }
}

@Suite struct RankingTests {
    let recipe = Recipe(stage: 4, subwayLine: 1, startingLines: 2, totalLines: 3, bricksPerLine: [2, 3], health: [6, 12],
                        ringsPerLine: [0, 1], trianglePercent: 0, bombPercent: 0, bombShapes: [], targetClosestApproach: [3, 5],
                        targetRandomWins: [1, 2])

    func run(_ strategy: BotStrategy, won: Bool, closest: Int, cleanup: Int = 2) -> BotRun {
        BotRun(strategy: strategy, seed: 0, won: won, turns: 10, aims: [], closestApproach: closest, turnsInDanger: 0,
               cleanupTurns: cleanup, ringsCollected: 0, totalLines: 3, initialLineCounter: 1)
    }

    func evaluation(seed: UInt64, greedyWon: Bool = true, closest: Int, ringWon: Bool = true, cleanup: Int = 2,
                    randomWins: Int = 1) -> Evaluation {
        Evaluation(recipe: recipe, seed: seed, layout: Layout(startingLines: [], lineSequence: []),
                   random: [run(.random, won: randomWins >= 1, closest: 4), run(.random, won: randomWins >= 2, closest: 0)],
                   greedy: run(.greedy, won: greedyWon, closest: closest, cleanup: cleanup),
                   ringSeeking: run(.ringSeeking, won: ringWon, closest: closest))
    }

    @Test func thePenaltyFollowsTheDocumentedRule() {
        #expect(evaluation(seed: 1, closest: 4).penalty == 0)                     // on target
        #expect(evaluation(seed: 1, closest: 7).penalty == 20)                    // 2 rows too easy
        #expect(evaluation(seed: 1, closest: 1).penalty == 20)                    // 2 rows too hard
        #expect(evaluation(seed: 1, greedyWon: false, closest: 0).penalty == 130) // greedy loses, 3 rows short
        #expect(evaluation(seed: 1, closest: 4, ringWon: false).penalty == 5)
        #expect(evaluation(seed: 1, closest: 4, cleanup: 8).penalty == 3)
        #expect(evaluation(seed: 1, closest: 4, randomWins: 0).penalty == 5)      // one win short of the target
        #expect(evaluation(seed: 1, closest: 4, randomWins: 2).penalty == 0)
    }

    @Test func rankingIsByPenaltyThenSeed() {
        let ranked = Ranking.ranked([evaluation(seed: 3, closest: 7), evaluation(seed: 9, closest: 4), evaluation(seed: 2, closest: 4)])
        #expect(ranked.map(\.seed) == [2, 9, 3])
    }

    @Test func theReasonReadsOnAPhone() {
        #expect(evaluation(seed: 1, closest: 4).reason ==
                "greedy wins, closest 4 rows (target 3 to 5); random wins 1 of 2 (target 1 to 2); ring-seeking wins; 2 cleanup turns")
    }
}

@Suite struct OutputTests {
    @Test func candidateNamesCarryStagePickAndSeed() {
        #expect(Output.candidateName(stage: 3, pick: 1, seed: 17) == "stage-03-pick-1-seed-17")
        #expect(Output.candidateName(stage: 14, pick: 2, seed: 5) == "stage-14-pick-2-seed-5")
        #expect(CandidateName("stage-14-pick-2-seed-5") == CandidateName(stage: 14, pick: 2, seed: 5))
        #expect(CandidateName("test-tiny") == nil)
        #expect(CandidateName("candidate-sample") == nil)
        #expect(CandidateName("stage-14-pick--seed-5") == nil)
    }

    @Test func onlyTheTopTwoPerStageBecomeCandidatesAndTheyLoad() throws {
        let ranking = RankingTests()
        let stage = Ranking.ranked([ranking.evaluation(seed: 5, closest: 4), ranking.evaluation(seed: 6, closest: 9),
                                    ranking.evaluation(seed: 7, closest: 3)])
        let files = Output.candidateFiles([stage])
        #expect(files.map(\.name) == ["stage-04-pick-1-seed-5", "stage-04-pick-2-seed-7"])
        for file in files {
            let loaded = try StageFile.decode(file.text).get()
            #expect(loaded.name == file.name)
        }
        let report = Output.report([stage], settings: EvaluationSettings())
        #expect(report.contains("## 4 St (line 1)"))
        #expect(report.contains("1. **stage-04-pick-1-seed-5**, penalty 0: greedy wins"))
        #expect(report.contains("Not shown: seed 6 (40)."))
        let csv = Output.csv([stage]).split(separator: "\n")
        #expect(csv.count == 4 && csv[1].hasPrefix("4,5,1,0,"))
    }
}

@Suite struct ShippedStopTests {
    let book = try! RecipeBook.load(Paths.recipes)

    @Test func theTenShippedStopsLoadAndFollowTheirRecipesAndTheRingCap() {
        // The frozen stops in stages/game must load, be named stage-01 to
        // stage-10, and still satisfy the generator's rule checks (including
        // never more than 6 rings on the board).
        let library = StageLibrary(directory: Paths.repo.appending(path: "stages/game"))
        #expect(library.failures.isEmpty)
        #expect(library.stages.count == 10)
        #expect(library.stages.map(\.name) == (1...10).map { String(format: "stage-%02d", $0) })
        for (index, stage) in library.stages.enumerated() {
            let recipe = book.recipe(for: index + 1)!
            #expect(stage.layout.layoutVersion == LineBuilder.layoutVersion, "\(stage.name)")
            #expect(LineBuilder.problems(stage.layout, recipe: recipe).isEmpty, "\(stage.name)")
        }
    }
}

@Suite struct EarlierKeepTests {
    let recipe = Recipe(stage: 3, subwayLine: 1, startingLines: 2, totalLines: 3, bricksPerLine: [2, 3], health: [6, 12],
                        ringsPerLine: [0, 1], trianglePercent: 0, bombPercent: 0, bombShapes: [], targetClosestApproach: [3, 5],
                        targetRandomWins: [1, 2])

    func evaluation(seed: UInt64) -> Evaluation {
        let run = BotRun(strategy: .greedy, seed: 0, won: true, turns: 10, aims: [], closestApproach: 3, turnsInDanger: 0,
                         cleanupTurns: 2, ringsCollected: 0, totalLines: 3, initialLineCounter: 1)
        return Evaluation(recipe: recipe, seed: seed, layout: Layout(startingLines: [], lineSequence: []),
                          random: [run], greedy: run, ringSeeking: run)
    }

    @Test func anEarlierKeepRankedLowerTakesTheLastPicksPlace() {
        let ranked = [[1, 2, 3, 4, 5].map { evaluation(seed: $0) }]
        let pinned = Output.pinning([Output.EarlierKeep(stage: 3, seed: 4)], in: ranked)
        #expect(pinned[0].map(\.seed) == [1, 4, 2, 3, 5])
    }

    @Test func anEarlierKeepAlreadyAmongThePicksStaysWhereItIs() {
        let ranked = [[1, 2, 3].map { evaluation(seed: $0) }]
        #expect(Output.pinning([Output.EarlierKeep(stage: 3, seed: 2)], in: ranked) == ranked)
        #expect(Output.pinning([Output.EarlierKeep(stage: 9, seed: 3)], in: ranked) == ranked) // another stage's keep
    }

    @Test func theReportMarksEarlierKeeps() {
        let ranked = [[1, 2, 3].map { evaluation(seed: $0) }]
        let text = Output.report(ranked, settings: EvaluationSettings(bot: BotSettings(searchStep: 4), randomRuns: 1),
                                 earlierKeeps: [Output.EarlierKeep(stage: 3, seed: 2)])
        #expect(text.contains("stage-03-pick-2-seed-2"))
        #expect(text.components(separatedBy: "Earlier keep.").count == 2) // marked once
        #expect(text.contains("**stage-03-pick-2-seed-2**, penalty") && text.contains("Earlier keep.\n"))
    }
}
