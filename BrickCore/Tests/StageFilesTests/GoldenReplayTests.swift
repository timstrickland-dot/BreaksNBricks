import Foundation
import Testing
@testable import BrickCore
@testable import StageFiles

/// The golden replays in `stages/test/replays/` still give their recorded
/// results, and the rules for recording new ones.
@Suite struct GoldenReplayTests {
    static let names = TestStages.names.flatMap { ["\($0)-cycle", "\($0)-mixed"] }
    static let directory = TestStages.directory.appending(path: "replays")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: directory.appending(path: "\(name).json"), encoding: .utf8)
    }

    func file(_ text: String) throws -> ReplayFile {
        switch ReplayFile.decode(text) {
        case .success(let f): return f
        case .failure(let p):
            Issue.record("didn't load: \(p.list.map(\.description))")
            throw CancellationError()
        }
    }

    // MARK: The golden replays themselves

    @Test func theReplayFilesAreExactlyTheExpectedOnes() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
        #expect(files == Self.names.sorted())
    }

    @Test(arguments: names)
    func eachGoldenReplayStillGivesItsRecordedResult(name: String) throws {
        let (loaded, _, check) = GoldenReplays.check(try Self.text(name), stagesDirectory: TestStages.directory)
        #expect(check == .matches, "\(name): \(check)")
        #expect(loaded?.expected != nil, "\(name) has no expected result")
    }

    @Test(arguments: names)
    func eachReplayFileIsInCanonicalForm(name: String) throws {
        let text = try Self.text(name)
        #expect(ReplayFile.encode(try file(text)) == text)
    }

    @Test func theGoldenReplaysCoverWinsAndLosses() throws {
        let outcomes = try Self.names.map { try file(try Self.text($0)).expected?.outcome }
        #expect(outcomes.contains("won") && outcomes.contains("lost"), "\(outcomes)")
    }

    @Test func theGoldenReplaysExerciseEveryKindOfContactAndEvent() throws {
        // Replays the goldens with the full log and counts what they cover, so
        // the set can't quietly stop exercising part of the simulation.
        var corners = 0, diagonals = 0, faces = 0, pockets = 0, brickTies = 0
        var fired = 0, blasted = 0, rings = 0, ringsLost = 0, spawned = 0
        for name in Self.names {
            let replay = try file(try Self.text(name)).replay
            let stage = try TestStages.load(replay.stageName)
            var play = StagePlay(layout: stage.layout)
            for aim in replay.aims where play.phase == .aiming {
                play.launch(aimIndex: aim)
                play.finishVolley()
            }
            for event in play.log {
                switch event {
                case .ball(.contact(let c)):
                    for s in c.surfaces {
                        switch s {
                        case .brickCorner: corners += 1
                        case .brickFace(_, .diagonal): diagonals += 1
                        case .brickFace: faces += 1
                        default: break
                        }
                    }
                    let bricks = Set(c.surfaces.compactMap { s -> CellPosition? in
                        switch s {
                        case .brickFace(let p, _), .brickCorner(let p, _): p
                        default: nil
                        }
                    })
                    if c.surfaces.count > 1 { pockets += 1 }
                    if bricks.count > 1 { brickTies += 1 }
                case .ball(.board(let e)):
                    switch e.kind {
                    case .bombFired: fired += 1
                    case .blasted: blasted += 1
                    case .ringCollected: rings += 1
                    default: break
                    }
                case .turnResolved(_, _, let r):
                    ringsLost += r.ringsLostAtWarningRow.count
                    if r.spawnedLine { spawned += 1 }
                default: break
                }
            }
        }
        print("Golden replay coverage: faces \(faces), diagonals \(diagonals), corners \(corners), "
              + "same-moment contacts \(pockets) (two bricks at once: \(brickTies)), bombs fired \(fired), "
              + "blasted \(blasted), rings taken \(rings), rings lost \(ringsLost), lines spawned \(spawned)")
        #expect(faces > 0 && diagonals > 0 && corners > 0 && pockets > 0)
        #expect(fired > 0 && blasted > 0 && rings > 0 && spawned > 0)
    }

    // MARK: Checking and the recording rule

    /// A golden replay's text with its fingerprint's first digit changed.
    func tampered() throws -> String {
        let text = try Self.text("test-tiny-cycle")
        let fingerprint = try #require(try file(text).expected?.fingerprint)
        let changed = (fingerprint.first == "0" ? "1" : "0") + fingerprint.dropFirst()
        return text.replacingOccurrences(of: fingerprint, with: changed)
    }

    @Test func aChangedResultIsReportedFieldByField() throws {
        let (_, _, check) = GoldenReplays.check(try tampered(), stagesDirectory: TestStages.directory)
        guard case .differs(let diffs) = check else {
            Issue.record("expected a difference, got \(check)")
            return
        }
        #expect(diffs.count == 1 && diffs[0].hasPrefix("fingerprint: expected"))
    }

    @Test func recordingKeepsAMatchingResult() throws {
        #expect(GoldenReplays.record(try Self.text("test-tiny-cycle"), stagesDirectory: TestStages.directory) == .keep)
    }

    @Test func recordingRefusesToOverwriteAChangedResultAtTheSameSimulationVersion() throws {
        let decision = GoldenReplays.record(try tampered(), stagesDirectory: TestStages.directory)
        guard case .refuse(let why) = decision else {
            Issue.record("expected a refusal, got \(decision)")
            return
        }
        #expect(why.contains("regression") && why.contains("SimulationVersion.current"))
    }

    @Test func recordingFillsInANewFile() throws {
        var bare = try file(try Self.text("test-tiny-cycle"))
        bare.expected = nil
        let decision = GoldenReplays.record(ReplayFile.encode(bare), stagesDirectory: TestStages.directory)
        #expect(decision == .record(try Self.text("test-tiny-cycle")))
    }

    @Test func recordingReplacesAResultOnceTheSimulationVersionHasMovedOn() throws {
        // A file from an older simulation version, with a stale result: re-recorded at the current version.
        let old = try tampered().replacingOccurrences(of: "\"simulationVersion\": 1", with: "\"simulationVersion\": 0")
        let decision = GoldenReplays.record(old, stagesDirectory: TestStages.directory)
        #expect(decision == .record(try Self.text("test-tiny-cycle")))
    }

    // MARK: Reading replay files

    @Test func replayFileProblemsAreAllReported() {
        let text = """
        {"stage": "x", "layoutVersion": 1, "seed": -1, "aims": [1, "two"], "extra": 0,
         "expected": {"outcome": "drawn", "turns": 1, "logEntries": 1, "fingerprint": "XYZ", "lineCounter": 0,
                      "volleySize": 100, "board": []}}
        """
        guard case .failure(let p) = ReplayFile.decode(text) else {
            Issue.record("should not load")
            return
        }
        #expect(p.list == [
            .unknownField("extra"),
            .missingField("simulationVersion"),
            .wrongType(field: "aims", expected: "a list of whole numbers"),
            .wrongType(field: "expected.outcome", expected: "\"won\", \"lost\" or \"aiming\""),
            .wrongType(field: "expected.fingerprint", expected: "16 lowercase hex digits"),
            .wrongType(field: "seed", expected: "a whole number from 0"),
        ])
    }

    @Test func aReplayFileWithoutAnExpectedResultLoads() throws {
        let f = try file("{\"stage\": \"s\", \"layoutVersion\": 2, \"simulationVersion\": 1, \"seed\": 7, \"aims\": [360, 0]}")
        #expect(f.replay == Replay(stageName: "s", layoutVersion: 2, simulationVersion: 1, seed: 7, aims: [360, 0]))
        #expect(f.expected == nil)
    }
}
