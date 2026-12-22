import Testing
@testable import BrickCore

/// Small builders for tests.
enum Make {
    static func plain(_ health: Int) -> Cell { .brick(Brick(.plain, health: health)) }
    static func line(_ cells: [Int: Cell], columns: Int = 9) -> Line {
        (1...columns).map { cells[$0] ?? .empty }
    }
    static let emptyLine: Line = Array(repeating: .empty, count: 9)
}

@Suite struct LayoutTests {
    @Test func defaultsMatchTheV1Rules() {
        let layout = Layout(startingLines: [], lineSequence: [])
        #expect(layout.rows == 11 && layout.columns == 9)
        #expect(layout.startingVolley == 100)
        #expect(layout.simulationVersion == SimulationVersion.current)
        #expect(layout.problems().isEmpty)
    }

    @Test func lineCountsFollowTheDoc() {
        // Total lines = starting rows + the initial line counter.
        let layout = Layout(startingLines: Array(repeating: Make.emptyLine, count: 6),
                            lineSequence: Array(repeating: Make.emptyLine, count: 31))
        #expect(layout.initialLineCounter == 31)
        #expect(layout.totalLines == 37)
    }

    @Test func reportsEveryProblemInOrder() {
        let layout = Layout(
            schemaVersion: 99,
            startingVolley: 105,
            startingLines: Array(repeating: Make.emptyLine, count: 10),
            lineSequence: [[.empty], Make.line([3: Make.plain(0)])]
        )
        #expect(layout.problems() == [
            .unsupportedSchemaVersion(99),
            .startingVolleyNot100(105),
            .tooManyStartingLines(count: 10, playableRows: 9),
            .wrongLineWidth(line: 11, cells: 1),
            .brickWithoutHealth(line: 12, column: 3),
        ])
    }

    @Test func rejectsATooSmallBoard() {
        let layout = Layout(rows: 2, startingLines: [], lineSequence: [])
        #expect(layout.problems().contains(.boardTooSmall(rows: 2, columns: 9)))
    }
}

@Suite struct BoardTests {
    let constants = SimulationConstants.v1

    @Test func startingLinesFillFromRowTwoDown() {
        let top = Make.line([1: Make.plain(5)])
        let second = Make.line([9: .ring])
        let layout = Layout(startingLines: [top, second], lineSequence: [])
        let board = Board(layout: layout, constants: constants)
        #expect(board[2, 1] == Make.plain(5))
        #expect(board[3, 9] == .ring)
        #expect(board.positions.filter { board[$0] != .empty }.count == 2)
    }

    @Test func rowsAndColumnsAreNumberedFromOne() {
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        #expect(board.playableRows == 2...10)
        #expect(board.warningRow == 11)
        #expect(board.contains(CellPosition(row: 1, column: 1)))
        #expect(board.contains(CellPosition(row: 11, column: 9)))
        #expect(!board.contains(CellPosition(row: 0, column: 1)))
        #expect(!board.contains(CellPosition(row: 12, column: 1)))
        #expect(!board.contains(CellPosition(row: 1, column: 10)))
    }

    @Test func positionsAreInReadingOrder() {
        let board = Board(rows: 3, columns: 2, unitsPerCell: 4096)
        #expect(board.positions == [
            CellPosition(row: 1, column: 1), CellPosition(row: 1, column: 2),
            CellPosition(row: 2, column: 1), CellPosition(row: 2, column: 2),
            CellPosition(row: 3, column: 1), CellPosition(row: 3, column: 2),
        ])
    }

    @Test func geometryHasTheFloorAtZeroAndRowOneAtTheTop() {
        let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        #expect(board.width == 9 * 4096)
        #expect(board.height == 11 * 4096)
        #expect(board.rect(of: CellPosition(row: 11, column: 1)) == Rect(minX: 0, minY: 0, maxX: 4096, maxY: 4096))
        #expect(board.rect(of: CellPosition(row: 1, column: 9)) ==
                Rect(minX: 8 * 4096, minY: 10 * 4096, maxX: 9 * 4096, maxY: 11 * 4096))
    }

    @Test func brickPositionsSkipRingsAndEmptyCells() {
        var board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
        board[5, 5] = .ring
        board[4, 2] = Make.plain(3)
        board[2, 8] = .brick(Brick(.triangle(.topLeft), health: 1))
        #expect(board.brickPositions == [CellPosition(row: 2, column: 8), CellPosition(row: 4, column: 2)])
        #expect(board.hasBricks)
    }
}

@Suite struct BlastShapeTests {
    let board = Board(rows: 11, columns: 9, unitsPerCell: 4096)
    let center = CellPosition(row: 5, column: 5)

    func cells(_ list: [(Int, Int)]) -> [CellPosition] {
        list.map { CellPosition(row: $0.0, column: $0.1) }.sorted()
    }

    @Test func rowBlastCoversTheWholeRow() {
        #expect(board.blastCells(of: .row, at: center) == cells([1, 2, 3, 4, 6, 7, 8, 9].map { (5, $0) }))
    }

    @Test func columnBlastCoversTheWholeColumn() {
        #expect(board.blastCells(of: .column, at: center) == cells([1, 2, 3, 4, 6, 7, 8, 9, 10, 11].map { ($0, 5) }))
    }

    @Test func crossIsRowPlusColumn() {
        let cross = board.blastCells(of: .cross, at: center)
        let union = (board.blastCells(of: .row, at: center) + board.blastCells(of: .column, at: center)).sorted()
        #expect(cross == union)
        #expect(cross.count == 18)
    }

    @Test func squareIncludesDiagonals() {
        #expect(board.blastCells(of: .square3x3, at: center) ==
                cells([(4, 4), (4, 5), (4, 6), (5, 4), (5, 6), (6, 4), (6, 5), (6, 6)]))
    }

    @Test func blastsClipAtTheEdges() {
        let corner = CellPosition(row: 1, column: 1)
        #expect(board.blastCells(of: .square3x3, at: corner) == cells([(1, 2), (2, 1), (2, 2)]))
        #expect(board.blastCells(of: .row, at: CellPosition(row: 3, column: 9)).count == 8)
    }

    @Test func overlappingShapeDataListsEachCellOnce() {
        // A shape whose offsets and rays overlap still lists each cell once.
        let shape = BlastShape(offsets: [CellOffset(rows: 0, columns: 1)], rays: [CellOffset(rows: 0, columns: 1)])
        #expect(board.blastCells(of: shape, at: center) == cells([(5, 6), (5, 7), (5, 8), (5, 9)]))
    }
}
