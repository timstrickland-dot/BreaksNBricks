import Foundation
import Testing
@testable import BrickCore
@testable import StageGenerator

enum Paths {
    static let repo = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let recipes = repo.appending(path: "stages/recipes.json")
}

@Suite struct RecipeTests {
    let book = try! RecipeBook.load(Paths.recipes)

    @Test func theBookHasTenValidRecipes() {
        // v1 is 10 stops.
        #expect(book.recipes.count == 10)
        #expect(book.recipes.map(\.stage) == Array(1...10))
        #expect(book.problems().isEmpty, "\(book.problems())")
    }

    @Test func threeSubwayLinesOfThreeThreeAndFourStops() {
        #expect(book.recipes.map(\.subwayLine) == [1, 1, 1, 2, 2, 2, 3, 3, 3, 3])
    }

    @Test func newMechanicsFirstAppearAtTheStartOfASubwayLine() {
        // Triangles at stop 4, bombs at stop 7 (design doc).
        #expect(book.recipes.first { $0.trianglePercent > 0 }?.stage == 4)
        #expect(book.recipes.first { $0.bombPercent > 0 }?.stage == 7)
    }

    @Test func aNewSubwayLineStartsEasierThanThePreviousOneEnded() {
        // So a new mechanic arrives on an easy stage.
        for stage in [4, 7] {
            let start = book.recipe(for: stage)!, end = book.recipe(for: stage - 1)!
            #expect(start.health[1] <= end.health[1] + 20, "stage \(stage)")
        }
    }

    @Test func difficultyRisesAcrossTheGame() {
        let lines = book.recipes.map(\.totalLines)
        #expect(lines == lines.sorted())
        #expect(lines.first == 15 && lines.last! >= 25)
        let toughest = book.recipes.map { $0.health[1] }
        #expect(toughest.first! < toughest.last!)
        #expect(book.recipes.map { $0.targetClosestApproach[0] }.first! > book.recipes.map { $0.targetClosestApproach[0] }.last!)
        #expect(book.recipes.map { $0.targetRandomWins[1] }.first! > book.recipes.map { $0.targetRandomWins[1] }.last!)
    }

    @Test func aClosestApproachTargetCanBeReached() {
        // Found by the first generator trial: a target of 4 to 7 rows can never
        // be met when a stage opens with 6 of its 9 playable rows filled.
        var r = book.recipe(for: 1)!
        r.targetClosestApproach = [4, 7]
        #expect(r.problems() == ["stage 1: targetClosestApproach must be two numbers, low to high, within 0...3"])
        for recipe in book.recipes { #expect(recipe.targetClosestApproach[1] <= 9 - recipe.startingLines) }
    }

    @Test func badRecipesAreReported() {
        var r = book.recipe(for: 1)!
        r.bricksPerLine = [3, 9] // a full line has no gap
        r.bombPercent = 10       // bombs without shapes
        #expect(r.problems() == [
            "stage 1: bricksPerLine must be two numbers, low to high, within 1...8",
            "stage 1: bombs need at least one bomb shape",
        ])
    }
}
