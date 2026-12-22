import Foundation
import Testing
@testable import BrickCore
@testable import StageFiles

@Suite struct CellCodeTests {
    @Test func everyCodeMeansWhatTheFormatDocSays() {
        let table: [(String, Cell)] = [
            (".", .empty),
            ("o", .ring),
            ("P40", .brick(Brick(.plain, health: 40))),
            ("TL25", .brick(Brick(.triangle(.topLeft), health: 25))),
            ("TR25", .brick(Brick(.triangle(.topRight), health: 25))),
            ("BL25", .brick(Brick(.triangle(.bottomLeft), health: 25))),
            ("BR25", .brick(Brick(.triangle(.bottomRight), health: 25))),
            ("*r30", .brick(Brick(.bomb(.row), health: 30))),
            ("*c30", .brick(Brick(.bomb(.column), health: 30))),
            ("*x30", .brick(Brick(.bomb(.cross), health: 30))),
            ("*s30", .brick(Brick(.bomb(.square3x3), health: 30))),
        ]
        for (code, cell) in table {
            #expect(CellCode.cell(for: code) == cell, "\(code)")
            #expect(CellCode.code(for: cell) == code, "\(code)")
        }
    }

    @Test func triangleLettersNameTheRightAngleCorner() {
        // TL fills the top-left corner and cuts away the bottom-right one, so
        // its outline has every cell corner except bottom-right, its full sides
        // are top and left, and its slanted face looks down and to the right.
        let cases: [(String, CellCorner, CellCorner, [BrickFace])] = [
            ("TL1", .topLeft, .bottomRight, [.top, .left]),
            ("TR1", .topRight, .bottomLeft, [.top, .right]),
            ("BL1", .bottomLeft, .topRight, [.bottom, .left]),
            ("BR1", .bottomRight, .topLeft, [.bottom, .right]),
        ]
        let rect = Rect(minX: 0, minY: 0, maxX: 4096, maxY: 4096)
        for (code, filled, cutAway, sides) in cases {
            guard case .brick(let brick) = CellCode.cell(for: code) else {
                Issue.record("\(code) should be a brick")
                continue
            }
            let corners = BrickGeometry.corners(brick.kind)
            #expect(corners.contains(filled) && !corners.contains(cutAway), "\(code)")
            #expect(Set(BrickGeometry.fullSides(brick.kind)) == Set(sides), "\(code)")
            let slanted = BrickGeometry.faces(brick.kind, rect: rect, table: .standard).first { $0.face == .diagonal }!
            let n = AimTable.standard.direction(slanted.normalIndex)
            let cut = BrickGeometry.point(cutAway, of: rect), fill = BrickGeometry.point(filled, of: rect)
            #expect(n.dot(cut - fill) > 0, "\(code): the slanted face looks toward the cut-away corner")
        }
    }

    @Test func invalidCodesAreRejected() {
        for bad in ["", "O", "p40", "P", "P0", "P040", "P-3", "P+3", "P1.5", "P 4", "TL", "TLx", "tl5", "Bq5", "B5",
                    "BR", "*r", "*", "*R5", "*q5", "**r5", "*r05", "x", "..", "P٣",
                    "Br30", "Bc30", "Bx30", "Bs30"] {
            #expect(CellCode.cell(for: bad) == nil, "\"\(bad)\" should be invalid")
        }
    }

    @Test func noBombCodeCanBeMistakenForATriangleCode() {
        // Bombs start with "*", so changing a letter's case can't
        // turn a triangle into a bomb. BR7 is a triangle; Br7 is not anything.
        #expect(CellCode.cell(for: "BR7") == .brick(Brick(.triangle(.bottomRight), health: 7)))
        #expect(CellCode.cell(for: "*r7") == .brick(Brick(.bomb(.row), health: 7)))
        #expect(CellCode.cell(for: "Br7") == nil)
        for (prefix, kind) in CellCode.prefixes {
            if case .bomb = kind { #expect(prefix.hasPrefix("*"), "\(prefix)") } else { #expect(!prefix.hasPrefix("*"), "\(prefix)") }
        }
    }

    @Test func oldBombCodesGetAClearMessage() {
        #expect(CellCode.replacementForRetiredBombCode("Br30") == "*r30")
        #expect(CellCode.replacementForRetiredBombCode("Bs7") == "*s7")
        for notOld in ["BR30", "Bq30", "Br", "Br0", "P30", "*r30"] {
            #expect(CellCode.replacementForRetiredBombCode(notOld) == nil, "\(notOld)")
        }
    }

    @Test func cellsWithoutACodeAreReported() {
        #expect(CellCode.code(for: .brick(Brick(.bomb(BlastShape(rays: [CellOffset(rows: 1, columns: 1)])), health: 5))) == nil)
        #expect(CellCode.code(for: .brick(Brick(.plain, health: 0))) == nil)
    }
}

@Suite struct StageFileTests {
    /// The example in docs/stage-file-format.md, read from the doc itself.
    static func docExample() throws -> String {
        let doc = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "docs/stage-file-format.md")
        let text = try String(contentsOf: doc, encoding: .utf8)
        let start = try #require(text.range(of: "```json\n"))
        let end = try #require(text.range(of: "```", range: start.upperBound..<text.endIndex))
        return String(text[start.upperBound..<end.lowerBound])
    }

    func load(_ text: String) throws -> StageFileContents {
        switch StageFile.decode(text) {
        case .success(let stage): return stage
        case .failure(let problems):
            Issue.record("expected the stage to load: \(problems.list)")
            throw CancellationError()
        }
    }

    func problems(_ text: String) -> [StageFile.Problem] {
        if case .failure(let p) = StageFile.decode(text) { return p.list }
        return []
    }

    /// A valid file with one field replaced.
    func file(replacing field: String, with json: String) -> String {
        let lines = ["\"name\": \"t\"", "\"schemaVersion\": 1", "\"simulationVersion\": 1", "\"layoutVersion\": 1",
                     "\"startingVolley\": 100", "\"rows\": 11", "\"columns\": 9",
                     "\"startingLines\": [\". . . . . . . . .\"]", "\"lineSequence\": []"]
        return "{" + lines.map { $0.hasPrefix("\"\(field)\"") ? "\"\(field)\": \(json)" : $0 }.joined(separator: ", ") + "}"
    }

    // MARK: The documented example

    @Test func theDocExampleLoadsAsDescribed() throws {
        let stage = try load(try Self.docExample())
        #expect(stage.name == "example")
        let l = stage.layout
        #expect(l.rows == 11 && l.columns == 9 && l.startingVolley == 100)
        #expect(l.initialLineCounter == 2 && l.totalLines == 4)

        // Starting lines fill from the top playable row down.
        let board = Board(layout: l, constants: .v1)
        #expect(board[2, 1] == .brick(Brick(.plain, health: 40)))
        #expect(board[2, 3] == .brick(Brick(.triangle(.topLeft), health: 25)))
        #expect(board[2, 5] == .ring)
        #expect(board[3, 2] == .brick(Brick(.bomb(.cross), health: 30)))
        #expect(board[3, 8] == .brick(Brick(.bomb(.square3x3), health: 30)))
        #expect((4...10).allSatisfy { r in (1...9).allSatisfy { board[r, $0] == .empty } })

        // The line sequence spawns first entry first.
        var play = StagePlay(layout: l)
        play.launch(aimIndex: 360)
        play.finishVolley()
        #expect(play.board[2, 1] == .brick(Brick(.triangle(.bottomLeft), health: 20)))
        #expect(play.board[2, 5] == .brick(Brick(.bomb(.row), health: 60)))
        #expect(play.lineCounter == 1)
    }

    @Test func theDocExampleIsInCanonicalForm() throws {
        let text = try Self.docExample()
        #expect(StageFile.encode(try load(text)) == text)
    }

    // MARK: Round trips

    @Test func writingThenReadingGivesBackTheSameStage() throws {
        let layout = Layout(
            startingLines: [Make.line([1: .ring, 4: .brick(Brick(.bomb(.column), health: 123_456)), 9: .brick(Brick(.triangle(.bottomRight), health: 3))])],
            lineSequence: [Make.emptyLine, Make.line([2: .brick(Brick(.plain, health: 1))])])
        let stage = StageFileContents(name: "round \"trip\" \\ test", layout: layout)
        let text = StageFile.encode(stage)
        #expect(try load(text) == stage)
        #expect(StageFile.encode(try load(text)) == text)
    }

    @Test func emptyListsAreWrittenAndReadBack() throws {
        let stage = StageFileContents(name: "empty", layout: Layout(startingLines: [], lineSequence: []))
        let text = StageFile.encode(stage)
        #expect(text.contains("\"startingLines\": []") && text.contains("\"lineSequence\": []"))
        #expect(try load(text) == stage)
    }

    @Test func extraSpacesBetweenCodesAreFine() throws {
        let text = file(replacing: "startingLines", with: "[\"P1    .  .\\t. . . . . o\"]")
        let stage = try load(text)
        #expect(stage.layout.startingLines[0][0] == .brick(Brick(.plain, health: 1)))
        #expect(stage.layout.startingLines[0][8] == .ring)
    }

    // MARK: Problems

    @Test func notJSONOrNotAnObject() {
        #expect(problems("{ nope") == [.notJSON])
        #expect(problems("[1, 2]") == [.notAnObject])
    }

    @Test func everyProblemIsReportedTogether() {
        let text = """
        {"name": 7, "schemaVersion": 1, "simulationVersion": 1, "layoutVersion": 1.5, "startingVolley": true,
         "rows": 11, "colums": 9, "startingLines": [". P0 . . . . . . .", ". . . . . . . . Q"],
         "lineSequence": "none"}
        """
        #expect(problems(text) == [
            .unknownField("colums"),
            .wrongType(field: "name", expected: "a string"),
            .wrongType(field: "layoutVersion", expected: "a whole number"),
            .wrongType(field: "startingVolley", expected: "a whole number"),
            .missingField("columns"),
            .unknownCode(list: "startingLines", line: 1, cell: 2, code: "P0"),
            .unknownCode(list: "startingLines", line: 2, cell: 9, code: "Q"),
            .wrongType(field: "lineSequence", expected: "a list of strings"),
        ])
    }

    @Test func aFileWithOldBombCodesSaysWhatToWriteInstead() {
        let text = file(replacing: "startingLines", with: "[\"Br30 . . . . . . . BR30\", \". . . . Bx5 . . . .\"]")
        let found = problems(text)
        #expect(found == [
            .retiredBombCode(list: "startingLines", line: 1, cell: 1, code: "Br30", replacement: "*r30"),
            .retiredBombCode(list: "startingLines", line: 2, cell: 5, code: "Bx5", replacement: "*x5"),
        ])
        #expect(found.first?.description ==
                "startingLines line 1, cell 1: \"Br30\" is the old bomb code; bombs are now written with *, so use \"*r30\"")
    }

    @Test func aDifferentSimulationVersionIsRejected() {
        #expect(problems(file(replacing: "simulationVersion", with: "2")) ==
                [.simulationVersionMismatch(file: 2, current: SimulationVersion.current)])
    }

    @Test func layoutProblemsArePassedThrough() {
        #expect(problems(file(replacing: "startingVolley", with: "105")) == [.layout(.startingVolleyNot100(105))])
        #expect(problems(file(replacing: "startingLines", with: "[\". . .\"]")) == [.layout(.wrongLineWidth(line: 1, cells: 3))])
        let tooMany = "[" + Array(repeating: "\". . . . . . . . .\"", count: 10).joined(separator: ", ") + "]"
        #expect(problems(file(replacing: "startingLines", with: tooMany)) ==
                [.layout(.tooManyStartingLines(count: 10, playableRows: 9))])
        #expect(problems(file(replacing: "schemaVersion", with: "2")) == [.layout(.unsupportedSchemaVersion(2))])
    }

    @Test func problemsReadClearly() {
        #expect(StageFile.Problem.unknownCode(list: "lineSequence", line: 3, cell: 4, code: "Q").description ==
                "lineSequence line 3, cell 4: unknown code \"Q\"")
        #expect(StageFile.Problem.missingField("rows").description == "missing field \"rows\"")
    }
}

/// Small builders, as in BrickCoreTests.
enum Make {
    static let emptyLine: Line = Array(repeating: .empty, count: 9)
    static func line(_ cells: [Int: Cell]) -> Line { (1...9).map { cells[$0] ?? .empty } }
}
