/// The board model: the grid and what each cell holds.
///
/// Rows and columns are numbered from 1, as in the design doc. Row 1 is the
/// empty buffer row at the top, the last row is the warning row at the bottom,
/// and the rows between are playable. Columns count from the left.
///
/// Geometry uses simulation units with `y` growing upward: the floor is `y = 0`,
/// the bottom edge of the warning row, and the top wall is `y = rows * unitsPerCell`.

/// A cell on the board, numbered from 1.
public struct CellPosition: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public var row: Int
    public var column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    /// Reading order: top row first, then left to right.
    public static func < (a: CellPosition, b: CellPosition) -> Bool {
        (a.row, a.column) < (b.row, b.column)
    }

    public var description: String { "r\(row)c\(column)" }
}

/// What a cell holds.
public enum Cell: Hashable, Sendable, Codable {
    case empty
    case brick(Brick)
    case ring
}

/// A breakable tile.
public struct Brick: Hashable, Sendable, Codable {
    public var kind: BrickKind
    /// Hits remaining. A brick with health above 0 is on the board.
    public var health: Int

    public init(_ kind: BrickKind, health: Int) {
        self.kind = kind
        self.health = health
    }
}

public enum BrickKind: Hashable, Sendable, Codable {
    case plain
    case triangle(TriangleOrientation)
    case bomb(BlastShape)
}

/// A triangle brick fills half its cell. The orientation names the corner where
/// its right angle sits; the slanted 45 degree face looks toward the opposite corner.
public enum TriangleOrientation: String, Hashable, Sendable, Codable, CaseIterable {
    case bottomLeft, bottomRight, topLeft, topRight
}

/// A step from one cell to another: rows grow downward, columns to the right.
public struct CellOffset: Hashable, Sendable, Codable {
    public var rows: Int
    public var columns: Int

    public init(rows: Int, columns: Int) {
        self.rows = rows
        self.columns = columns
    }
}

/// Which cells a bomb's blast removes, as data.
///
/// `offsets` are single cells relative to the bomb. Each of `rays` repeats its
/// step from the bomb to the edge of the board. A row blast is two rays, left and
/// right; a 3 x 3 blast is eight offsets. New shapes (like the parked diagonal
/// bomb) are new data, not new code.
public struct BlastShape: Hashable, Sendable, Codable {
    public var offsets: [CellOffset]
    public var rays: [CellOffset]

    public init(offsets: [CellOffset] = [], rays: [CellOffset] = []) {
        self.offsets = offsets
        self.rays = rays
    }

    static let left = CellOffset(rows: 0, columns: -1)
    static let right = CellOffset(rows: 0, columns: 1)
    static let up = CellOffset(rows: -1, columns: 0)
    static let down = CellOffset(rows: 1, columns: 0)

    public static let row = BlastShape(rays: [left, right])
    public static let column = BlastShape(rays: [up, down])
    public static let cross = BlastShape(rays: [left, right, up, down])
    public static let square3x3 = BlastShape(offsets: [
        CellOffset(rows: -1, columns: -1), CellOffset(rows: -1, columns: 0), CellOffset(rows: -1, columns: 1),
        CellOffset(rows: 0, columns: -1), CellOffset(rows: 0, columns: 1),
        CellOffset(rows: 1, columns: -1), CellOffset(rows: 1, columns: 0), CellOffset(rows: 1, columns: 1),
    ])
}

/// An axis-aligned rectangle in simulation units.
public struct Rect: Hashable, Sendable {
    public var minX: Int64
    public var minY: Int64
    public var maxX: Int64
    public var maxY: Int64
}

/// The grid and its contents at one moment.
public struct Board: Hashable, Sendable {
    public let rows: Int
    public let columns: Int
    public let unitsPerCell: Int64
    /// Row-major, top row first. Read and write through the subscript.
    private var cells: [Cell]

    public init(rows: Int, columns: Int, unitsPerCell: Int64) {
        precondition(rows >= 3 && columns >= 1, "a board needs a buffer row, a playable row and a warning row")
        self.rows = rows
        self.columns = columns
        self.unitsPerCell = unitsPerCell
        cells = Array(repeating: .empty, count: rows * columns)
    }

    /// The board at the start of a stage: the layout's starting lines fill the
    /// playable rows from the top (row 2) down.
    public init(layout: Layout, constants: SimulationConstants) {
        precondition(layout.problems().isEmpty, "invalid layout: \(layout.problems())")
        self.init(rows: layout.rows, columns: layout.columns, unitsPerCell: constants.unitsPerCell)
        for (i, line) in layout.startingLines.enumerated() {
            place(line, inRow: Board.topPlayableRow + i)
        }
    }

    public static let topPlayableRow = 2
    public var warningRow: Int { rows }
    public var playableRows: ClosedRange<Int> { Board.topPlayableRow...(rows - 1) }

    public func contains(_ p: CellPosition) -> Bool {
        (1...rows).contains(p.row) && (1...columns).contains(p.column)
    }

    public subscript(_ p: CellPosition) -> Cell {
        get {
            precondition(contains(p), "\(p) is off the board")
            return cells[(p.row - 1) * columns + (p.column - 1)]
        }
        set {
            precondition(contains(p), "\(p) is off the board")
            cells[(p.row - 1) * columns + (p.column - 1)] = newValue
        }
    }

    public subscript(row: Int, column: Int) -> Cell {
        get { self[CellPosition(row: row, column: column)] }
        set { self[CellPosition(row: row, column: column)] = newValue }
    }

    /// Writes a line into a row, replacing what was there.
    public mutating func place(_ line: Line, inRow row: Int) {
        precondition(line.count == columns, "a line has \(line.count) cells, the board has \(columns) columns")
        for (i, cell) in line.enumerated() {
            self[row, i + 1] = cell
        }
    }

    /// Every position on the board in reading order (top row first, left to right).
    public var positions: [CellPosition] {
        (1...rows).flatMap { r in (1...columns).map { c in CellPosition(row: r, column: c) } }
    }

    /// Positions of all bricks in reading order.
    public var brickPositions: [CellPosition] {
        positions.filter { if case .brick = self[$0] { true } else { false } }
    }

    public var hasBricks: Bool { !brickPositions.isEmpty }

    /// A ball hits the brick at `p` for `damage`. Returns everything that
    /// happened, in order.
    ///
    /// A brick whose health reaches 0 is removed. If it was a bomb, it fires,
    /// and the whole chain resolves here, before anything else moves:
    /// - A blast removes every brick in its cells outright, in reading order.
    ///   Rings are untouched.
    /// - A bomb caught in a blast is removed and fires too, whatever its health.
    /// - Bombs fire from a first-in, first-out queue in the order they were
    ///   caught, and each fires at most once (a bomb is removed when caught, so
    ///   a later blast can't catch it again).
    public mutating func hit(_ p: CellPosition, damage: Int) -> [BoardEvent.Kind] {
        guard case .brick(var brick) = self[p] else {
            preconditionFailure("no brick at \(p) to hit")
        }
        brick.health -= damage
        guard brick.health <= 0 else {
            self[p] = .brick(brick)
            return [.damaged(p, healthLeft: brick.health)]
        }
        self[p] = .empty
        var happened: [BoardEvent.Kind] = [.broken(p)]
        guard case .bomb(let shape) = brick.kind else { return happened }

        var queue: [(position: CellPosition, shape: BlastShape)] = [(p, shape)]
        var next = 0
        while next < queue.count {
            let (bomb, blast) = queue[next]
            next += 1
            happened.append(.bombFired(bomb))
            for cell in blastCells(of: blast, at: bomb) {
                guard case .brick(let caught) = self[cell] else { continue }
                self[cell] = .empty
                happened.append(.blasted(cell, byBomb: bomb))
                if case .bomb(let caughtShape) = caught.kind {
                    queue.append((cell, caughtShape))
                }
            }
        }
        return happened
    }

    /// Moves every brick and ring down one row. The buffer row at the top is left
    /// empty. Rings that arrive in the warning row are removed (they have no
    /// effect); their positions are returned in reading order.
    public mutating func descend() -> [CellPosition] {
        precondition(!(1...columns).contains { if case .brick = self[warningRow, $0] { true } else { false } },
                     "a brick is already in the warning row")
        for row in stride(from: rows, through: 2, by: -1) {
            for column in 1...columns {
                self[row, column] = self[row - 1, column]
            }
        }
        for column in 1...columns {
            self[1, column] = .empty
        }
        var removed: [CellPosition] = []
        for column in 1...columns where self[warningRow, column] == .ring {
            self[warningRow, column] = .empty
            removed.append(CellPosition(row: warningRow, column: column))
        }
        return removed
    }

    /// Whether any brick has reached the warning row.
    public var brickInWarningRow: Bool {
        (1...columns).contains { if case .brick = self[warningRow, $0] { true } else { false } }
    }

    // MARK: Geometry

    public var width: Int64 { Int64(columns) * unitsPerCell }
    public var height: Int64 { Int64(rows) * unitsPerCell }

    /// The square a cell occupies, in simulation units.
    public func rect(of p: CellPosition) -> Rect {
        let minX = Int64(p.column - 1) * unitsPerCell
        let minY = Int64(rows - p.row) * unitsPerCell
        return Rect(minX: minX, minY: minY, maxX: minX + unitsPerCell, maxY: minY + unitsPerCell)
    }

    // MARK: Blasts

    /// The cells a bomb at `origin` would blast, in reading order, clipped to the
    /// board, without the bomb's own cell. Empty cells are included; what a blast
    /// does to each cell is the caller's business.
    public func blastCells(of shape: BlastShape, at origin: CellPosition) -> [CellPosition] {
        var hit: [CellPosition] = []
        func add(_ p: CellPosition) {
            if contains(p) && p != origin && !hit.contains(p) { hit.append(p) }
        }
        for o in shape.offsets {
            add(CellPosition(row: origin.row + o.rows, column: origin.column + o.columns))
        }
        for ray in shape.rays where ray != CellOffset(rows: 0, columns: 0) {
            var p = CellPosition(row: origin.row + ray.rows, column: origin.column + ray.columns)
            while contains(p) {
                add(p)
                p = CellPosition(row: p.row + ray.rows, column: p.column + ray.columns)
            }
        }
        return hit.sorted()
    }
}
