import Foundation
import Testing
@testable import BrickCore
@testable import StageFiles

@Suite struct StageLibraryTests {
    @Test func theTestStagesAllLoad() {
        let library = StageLibrary(directory: TestStages.directory)
        #expect(library.entries.map(\.fileName) == TestStages.names)
        #expect(library.failures.isEmpty)
        #expect(library.stages.map(\.name) == TestStages.names)
    }

    @Test func aBrokenStageIsKeptWithItsProblemsAndTheRestStillLoad() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "stage-library-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let good = try TestStages.text("test-tiny")
        try good.write(to: folder.appending(path: "test-tiny.json"), atomically: true, encoding: .utf8)
        try good.replacingOccurrences(of: "P10", with: "Q10")
            .write(to: folder.appending(path: "bad-code.json"), atomically: true, encoding: .utf8)
        try good.write(to: folder.appending(path: "renamed.json"), atomically: true, encoding: .utf8)
        try "not json".write(to: folder.appending(path: "garbage.json"), atomically: true, encoding: .utf8)
        try "ignored".write(to: folder.appending(path: "notes.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appending(path: "replays"), withIntermediateDirectories: true)
        try good.write(to: folder.appending(path: "replays/inside.json"), atomically: true, encoding: .utf8)

        let library = StageLibrary(directory: folder)
        #expect(library.entries.map(\.fileName) == ["bad-code", "garbage", "renamed", "test-tiny"])
        #expect(library.stages.map(\.name) == ["test-tiny"])
        let problems = Dictionary(uniqueKeysWithValues: library.failures.map { ($0.fileName, $0.problems) })
        #expect(problems["bad-code"]?.first == .unknownCode(list: "startingLines", line: 1, cell: 3, code: "Q10"))
        #expect(problems["garbage"] == [.notJSON])
        #expect(problems["renamed"] == [.nameDoesNotMatchFile(name: "test-tiny", file: "renamed")])
        #expect(StageFile.Problem.nameDoesNotMatchFile(name: "a", file: "b").description ==
                "the stage is named \"a\" but the file is \"b.json\"")
    }

    @Test func aMissingFolderIsAnEmptyLibrary() {
        let library = StageLibrary(directory: URL(filePath: "/nonexistent/\(UUID().uuidString)"))
        #expect(library.entries.isEmpty)
    }
}
