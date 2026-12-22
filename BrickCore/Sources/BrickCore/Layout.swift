/// One line of a stage: a row's worth of cells, left to right.
public typealias Line = [Cell]

/// The saved data for a stage, held in memory.
///
/// The file format is described in `docs/stage-file-format.md`; this is the
/// shape it loads into. The version fields are here from day one so every
/// layout records what it was made with.
public struct Layout: Hashable, Sendable {
    public static let currentSchemaVersion = 1
    /// The v1 rule: every stage starts with this many balls.
    public static let v1StartingVolley = 100

    public var schemaVersion: Int
    public var simulationVersion: Int
    public var layoutVersion: Int
    public var startingVolley: Int
    public var rows: Int
    public var columns: Int
    /// Lines on the board when the stage opens, top to bottom, filling from row 2.
    public var startingLines: [Line]
    /// Lines still to spawn, in order. Its length is the initial line counter.
    public var lineSequence: [Line]

    public init(
        schemaVersion: Int = Layout.currentSchemaVersion,
        simulationVersion: Int = SimulationVersion.current,
        layoutVersion: Int = 1,
        startingVolley: Int = Layout.v1StartingVolley,
        rows: Int = 11,
        columns: Int = 9,
        startingLines: [Line],
        lineSequence: [Line]
    ) {
        self.schemaVersion = schemaVersion
        self.simulationVersion = simulationVersion
        self.layoutVersion = layoutVersion
        self.startingVolley = startingVolley
        self.rows = rows
        self.columns = columns
        self.startingLines = startingLines
        self.lineSequence = lineSequence
    }

    /// The line counter's value when the stage opens.
    public var initialLineCounter: Int { lineSequence.count }

    /// Total lines in the stage: starting lines plus the lines still to spawn.
    public var totalLines: Int { startingLines.count + lineSequence.count }

    public enum Problem: Hashable, Sendable {
        case unsupportedSchemaVersion(Int)
        case boardTooSmall(rows: Int, columns: Int)
        case startingVolleyNot100(Int)
        case tooManyStartingLines(count: Int, playableRows: Int)
        case wrongLineWidth(line: Int, cells: Int)
        case brickWithoutHealth(line: Int, column: Int)
    }

    /// Everything wrong with this layout, in a fixed order. Empty means valid.
    /// Lines are numbered from 1 across the starting lines and then the sequence.
    public func problems() -> [Problem] {
        var found: [Problem] = []
        if schemaVersion != Layout.currentSchemaVersion { found.append(.unsupportedSchemaVersion(schemaVersion)) }
        if rows < 3 || columns < 1 { found.append(.boardTooSmall(rows: rows, columns: columns)) }
        if startingVolley != Layout.v1StartingVolley { found.append(.startingVolleyNot100(startingVolley)) }
        let playable = max(0, rows - 2)
        if startingLines.count > playable {
            found.append(.tooManyStartingLines(count: startingLines.count, playableRows: playable))
        }
        for (i, line) in (startingLines + lineSequence).enumerated() {
            if line.count != columns { found.append(.wrongLineWidth(line: i + 1, cells: line.count)) }
            for (c, cell) in line.enumerated() {
                if case .brick(let b) = cell, b.health <= 0 {
                    found.append(.brickWithoutHealth(line: i + 1, column: c + 1))
                }
            }
        }
        return found
    }
}
