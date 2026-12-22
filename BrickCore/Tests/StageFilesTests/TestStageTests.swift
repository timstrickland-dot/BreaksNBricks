import Foundation
import Testing
@testable import BrickCore
@testable import StageFiles

/// The hand-written test stages in `stages/test/` at the repo root.
enum TestStages {
    static let names = ["test-bombs-rings", "test-squares", "test-tiny", "test-triangles"]

    static let directory = URL(filePath: #filePath)
        .deletingLastPathComponent() // StageFilesTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // BrickCore
        .deletingLastPathComponent() // repo root
        .appending(path: "stages/test")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: directory.appending(path: "\(name).json"), encoding: .utf8)
    }

    static func load(_ name: String) throws -> StageFileContents {
        switch StageFile.decode(try text(name)) {
        case .success(let stage): return stage
        case .failure(let problems):
            Issue.record("\(name) didn't load: \(problems.list.map(\.description))")
            throw CancellationError()
        }
    }

    /// Every cell in a stage, starting lines and sequence alike.
    static func cells(_ layout: Layout) -> [Cell] {
        (layout.startingLines + layout.lineSequence).flatMap { $0 }
    }
}

@Suite struct TestStageTests {
    /// A fixed cycle of aims, used to play each stage to its end.
    static let aims = [300, 420, 360, 250, 470, 330, 390]

    @Test func theTestStagesAreExactlyTheExpectedFiles() throws {
        let files = try FileManager.default.contentsOfDirectory(at: TestStages.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
        #expect(files == TestStages.names)
    }

    @Test(arguments: TestStages.names)
    func loadsCleanlyAndIsInCanonicalForm(name: String) throws {
        let text = try TestStages.text(name)
        let stage = try TestStages.load(name)
        #expect(stage.name == name)
        #expect(stage.layout.startingVolley == 100 && stage.layout.rows == 11 && stage.layout.columns == 9)
        #expect(StageFile.encode(stage) == text)
    }

    @Test(arguments: TestStages.names)
    func playsToAWinOrALoss(name: String) throws {
        let stage = try TestStages.load(name)
        var play = StagePlay(layout: stage.layout)
        var turn = 0
        while play.phase == .aiming && turn < 80 {
            play.launch(aimIndex: Self.aims[turn % Self.aims.count])
            play.finishVolley()
            turn += 1
        }
        #expect(play.phase == .won || play.phase == .lost, "\(name) still \(play.phase) after \(turn) turns")
    }

    @Test func eachStageHoldsWhatItsNameSays() throws {
        func kinds(_ name: String) throws -> [BrickKind] {
            TestStages.cells(try TestStages.load(name).layout).compactMap { if case .brick(let b) = $0 { b.kind } else { nil } }
        }
        #expect(try kinds("test-squares").allSatisfy { $0 == .plain })
        #expect(try !TestStages.cells(TestStages.load("test-squares").layout).contains(.ring))

        let triangles = try kinds("test-triangles")
        for o in TriangleOrientation.allCases { #expect(triangles.contains(.triangle(o)), "\(o)") }
        #expect(!triangles.contains { if case .bomb = $0 { true } else { false } })

        let bombs = try kinds("test-bombs-rings")
        for shape in [BlastShape.row, .column, .cross, .square3x3] { #expect(bombs.contains(.bomb(shape))) }
        #expect(try TestStages.cells(TestStages.load("test-bombs-rings").layout).contains(.ring))

        let tiny = try TestStages.load("test-tiny").layout
        #expect(tiny.totalLines <= 3)
    }
}
