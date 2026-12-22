import BrickCore
import Foundation

/// How to build one stage: the design doc's knobs (line count, bricks per
/// line, health range, ring count, allowed brick types, difficulty) plus the
/// bot's target, used to rank candidates. Loaded from `stages/recipes.json`.
public struct Recipe: Codable, Hashable, Sendable {
    public var stage: Int
    /// Which subway line (and difficulty band) the stage belongs to, from 1.
    public var subwayLine: Int
    public var startingLines: Int
    public var totalLines: Int
    /// Bricks in one line, from the first number to the second.
    public var bricksPerLine: [Int]
    /// Brick health from the first number (the first line) rising to the
    /// second (the last line).
    public var health: [Int]
    public var ringsPerLine: [Int]
    /// The share of bricks that are triangles, 0 to 100.
    public var trianglePercent: Int
    /// The share of bricks that are bombs, 0 to 100.
    public var bombPercent: Int
    /// Bomb shapes allowed: "row", "column", "cross", "square" (3 x 3).
    public var bombShapes: [String]
    /// The closest approach (rows left above the warning row) the greedy bot
    /// should see. It can't be more than the empty rows a stage opens with.
    public var targetClosestApproach: [Int]
    /// How many of the random-angle runs should win: many on an easy stage,
    /// few on a hard one. Finer than closest approach, which has few values.
    public var targetRandomWins: [Int]

    public var blastShapes: [BlastShape] {
        bombShapes.compactMap { name in
            switch name {
            case "row": .row
            case "column": .column
            case "cross": .cross
            case "square": .square3x3
            default: nil
            }
        }
    }

    /// Everything wrong with this recipe, in a fixed order.
    public func problems(rows: Int = 11, columns: Int = 9) -> [String] {
        var found: [String] = []
        func range(_ name: String, _ r: [Int], within: ClosedRange<Int>) {
            if r.count != 2 || r[0] > r[1] || !within.contains(r[0]) || !within.contains(r[1]) {
                found.append("stage \(stage): \(name) must be two numbers, low to high, within \(within)")
            }
        }
        if !(1...(rows - 2)).contains(startingLines) { found.append("stage \(stage): startingLines must be 1 to \(rows - 2)") }
        if totalLines < startingLines { found.append("stage \(stage): totalLines is less than startingLines") }
        range("bricksPerLine", bricksPerLine, within: 1...(columns - 1)) // every line keeps a gap
        range("health", health, within: 1...100_000)
        range("ringsPerLine", ringsPerLine, within: 0...columns)
        // A stage opens with startingLines filled out of rows - 2 playable rows.
        range("targetClosestApproach", targetClosestApproach, within: 0...max(0, rows - 2 - startingLines))
        range("targetRandomWins", targetRandomWins, within: 0...100)
        if !(0...100).contains(trianglePercent) || !(0...100).contains(bombPercent) || trianglePercent + bombPercent > 100 {
            found.append("stage \(stage): trianglePercent and bombPercent must be 0 to 100 and add up to at most 100")
        }
        if bombPercent > 0 && blastShapes.isEmpty { found.append("stage \(stage): bombs need at least one bomb shape") }
        if blastShapes.count != bombShapes.count { found.append("stage \(stage): unknown bomb shape in \(bombShapes)") }
        return found
    }
}

/// The recipes file: `{"recipes": [...]}`, one recipe per stage, in order.
public struct RecipeBook: Codable, Hashable, Sendable {
    public var recipes: [Recipe]

    public static func load(_ url: URL) throws -> RecipeBook {
        try JSONDecoder().decode(RecipeBook.self, from: Data(contentsOf: url))
    }

    public func recipe(for stage: Int) -> Recipe? { recipes.first { $0.stage == stage } }

    /// Everything wrong with the book: each recipe's problems, and stages that
    /// aren't numbered 1, 2, 3 ... in order.
    public func problems() -> [String] {
        var found = recipes.flatMap { $0.problems() }
        if recipes.map(\.stage) != Array(1..<(recipes.count + 1)) {
            found.append("recipes must be numbered 1, 2, 3 ... in order")
        }
        return found
    }
}
