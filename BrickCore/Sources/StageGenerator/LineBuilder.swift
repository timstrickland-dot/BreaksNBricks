import BrickCore

/// Builds a stage's lines from its recipe and a seed (design doc pipeline,
/// step 2). The same recipe and seed always give the same stage.
///
/// Each line gets a pattern (mirrored, blocks, or scattered) with at least
/// one gap; bricks are plain, triangles or bombs in the recipe's shares, at
/// most one bomb per line; health rises from the recipe's low value on the
/// first line to its high value on the last, give or take a tenth; rings go
/// in empty cells, never more than `maxRingsOnBoard` on the board at once.
public enum LineBuilder {
    public static let columns = 9
    /// Never more than 6 rings on the board at any time, when a stop opens or as new lines come in.
    public static let maxRingsOnBoard = 6
    /// The `layoutVersion` of every stage this builds. Bump it whenever a
    /// change makes the same recipe and seed build a different stage, so marks
    /// made on the old layout (they belong to one layout version) no
    /// longer apply to the new one. 2: the ring cap.
    public static let layoutVersion = 2

    public static func layout(for recipe: Recipe, seed: UInt64) -> Layout {
        // Mix the stage number into the seed, so seed 1 differs between stages.
        var rng = SeededGenerator(seed: seed &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(recipe.stage))
        let lines = (0..<recipe.totalLines).map { line(at: $0, of: recipe, rng: &rng) }
        var layout = Layout(layoutVersion: layoutVersion, startingLines: Array(lines.prefix(recipe.startingLines)),
                            lineSequence: Array(lines.dropFirst(recipe.startingLines)))
        capRings(&layout, seed: seed)
        return layout
    }

    /// The lines in the order they reach the board: the starting lines from
    /// the bottom one up, then the line sequence. The board holds at most
    /// one playable row's worth of them at a time, a run of consecutive lines
    /// in this order (rings are removed at the warning row).
    static func arrivalOrder(_ layout: Layout) -> [Line] {
        layout.startingLines.reversed() + layout.lineSequence
    }

    static func ringCount(_ line: Line) -> Int { line.filter { $0 == .ring }.count }

    /// Removes rings until no run of lines that can share the board holds
    /// more than `maxRingsOnBoard`. Works through the lines in arrival order,
    /// taking rings off the newest line in each run, so the recipe's per-line
    /// ranges apply under the cap. Uses its own generator, so the rest of the
    /// stage is the same as without the cap.
    static func capRings(_ layout: inout Layout, seed: UInt64) {
        var rng = SeededGenerator(seed: seed ^ 0x5249_4E47_4341_5021) // "RINGCAP!"
        var lines = arrivalOrder(layout)
        let window = max(layout.rows - 2, 1)
        for i in lines.indices {
            var rings = lines[max(0, i - window + 1)...i].map(ringCount).reduce(0, +)
            while rings > maxRingsOnBoard {
                let ringCells = lines[i].indices.filter { lines[i][$0] == .ring }
                lines[i][ringCells[rng.next(in: 0...(ringCells.count - 1))]] = .empty
                rings -= 1
            }
        }
        let starting = layout.startingLines.count
        layout.startingLines = Array(lines.prefix(starting).reversed())
        layout.lineSequence = Array(lines.dropFirst(starting))
    }

    static func line(at index: Int, of recipe: Recipe, rng: inout SeededGenerator) -> Line {
        let count = rng.next(in: recipe.bricksPerLine[0]...recipe.bricksPerLine[1])
        let columns = brickColumns(count: count, rng: &rng)
        let mirrored = columns.mirrored

        // Health rises across the stage, with up to a tenth either way.
        let (low, high) = (recipe.health[0], recipe.health[1])
        let base = low + (high - low) * index / max(recipe.totalLines - 1, 1)
        let jitter = max(base / 10, 1)

        var line: Line = Array(repeating: .empty, count: Self.columns)
        var hasBomb = false
        let shapes = recipe.blastShapes
        for column in columns.list {
            let health = max(1, base + rng.next(in: -jitter...jitter))
            let roll = rng.next(in: 0...99)
            let kind: BrickKind
            if roll < recipe.bombPercent && !hasBomb && !shapes.isEmpty {
                kind = .bomb(shapes[rng.next(in: 0...(shapes.count - 1))])
                hasBomb = true
            } else if roll < recipe.bombPercent + recipe.trianglePercent {
                kind = .triangle(TriangleOrientation.allCases[rng.next(in: 0...3)])
            } else {
                kind = .plain
            }
            line[column - 1] = .brick(Brick(kind, health: health))
        }
        if mirrored { mirror(&line) }

        let ringCount = rng.next(in: recipe.ringsPerLine[0]...recipe.ringsPerLine[1])
        for _ in 0..<ringCount {
            let open = line.indices.filter { line[$0] == .empty }
            guard open.count > 1 else { break } // always leave a true gap
            line[open[rng.next(in: 0...(open.count - 1))]] = .ring
        }
        return line
    }

    /// Which columns get bricks. Mirrored patterns pick the left half (and
    /// maybe the middle); `mirror` then copies it to the right.
    static func brickColumns(count: Int, rng: inout SeededGenerator) -> (list: [Int], mirrored: Bool) {
        switch rng.next(in: 0...2) {
        case 0: // mirrored
            var left = Array(1...4)
            var chosen: [Int] = []
            for _ in 0..<(count / 2) { chosen.append(left.remove(at: rng.next(in: 0...(left.count - 1)))) }
            if count % 2 == 1 { chosen.append(5) }
            return (chosen.sorted(), true)
        case 1: // one block of neighboring bricks
            let start = rng.next(in: 1...(Self.columns - count + 1))
            return (Array(start..<(start + count)), false)
        default: // scattered
            var all = Array(1...Self.columns)
            var chosen: [Int] = []
            for _ in 0..<count { chosen.append(all.remove(at: rng.next(in: 0...(all.count - 1)))) }
            return (chosen.sorted(), false)
        }
    }

    /// Copies columns 1 to 4 onto 9 to 6, flipping triangles left to right.
    static func mirror(_ line: inout Line) {
        for column in 1...4 {
            var cell = line[column - 1]
            if case .brick(var brick) = cell {
                if case .triangle(let o) = brick.kind {
                    let flipped: TriangleOrientation = switch o {
                    case .topLeft: .topRight
                    case .topRight: .topLeft
                    case .bottomLeft: .bottomRight
                    case .bottomRight: .bottomLeft
                    }
                    brick.kind = .triangle(flipped)
                }
                if case .bomb = brick.kind { brick.kind = .plain } // keeps at most one bomb per line
                cell = .brick(brick)
            }
            line[Self.columns - column] = cell
        }
    }

    // MARK: Rule checks

    /// The design doc's rule checks (pipeline step 3): every line has a gap,
    /// no line has more than one bomb, health stays within the recipe's
    /// range (allowing the tenth either way), and the board never holds more
    /// than `maxRingsOnBoard` rings. Empty means the stage passes.
    public static func problems(_ layout: Layout, recipe: Recipe) -> [String] {
        var found = layout.problems().map { "layout: \($0)" }
        let low = max(1, recipe.health[0] - max(recipe.health[0] / 10, 1))
        let high = recipe.health[1] + max(recipe.health[1] / 10, 1)
        for (i, line) in (layout.startingLines + layout.lineSequence).enumerated() {
            if !line.contains(where: { if case .brick = $0 { false } else { true } }) {
                found.append("line \(i + 1) has no gap")
            }
            let bombs = line.filter { if case .brick(let b) = $0, case .bomb = b.kind { true } else { false } }.count
            if bombs > 1 { found.append("line \(i + 1) has \(bombs) bombs") }
            for cell in line {
                if case .brick(let b) = cell, !(low...high).contains(b.health) {
                    found.append("line \(i + 1) has health \(b.health), outside \(low)...\(high)")
                }
            }
        }
        let arrival = arrivalOrder(layout), window = max(layout.rows - 2, 1)
        for i in arrival.indices {
            let first = max(0, i - window + 1)
            let rings = arrival[first...i].map(ringCount).reduce(0, +)
            if rings > maxRingsOnBoard {
                found.append("\(rings) rings on the board when arriving line \(i + 1) comes in (cap \(maxRingsOnBoard))")
                break
            }
        }
        if layout.totalLines != recipe.totalLines { found.append("\(layout.totalLines) lines, recipe says \(recipe.totalLines)") }
        return found
    }
}
