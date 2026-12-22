// Checks or records the golden replays in stages/test/replays/.
//
//   swift run golden-replays           check every replay against its expected result
//   swift run golden-replays record    fill in expected results for new replay files
//
// Recording never replaces an existing expected result while the simulation
// version is unchanged: a changed result is either a regression to fix, or a
// deliberate physics change that must bump SimulationVersion.current (and the
// stage files' simulationVersion) first. Describe the change in the commit message.

import BrickCore
import Foundation
import StageFiles

let arguments = Array(CommandLine.arguments.dropFirst())
let mode = arguments.first ?? "check"
guard ["check", "record"].contains(mode) else {
    print("usage: golden-replays [check|record]")
    exit(2)
}

// Find stages/test by walking up from the current directory.
var directory = URL(filePath: FileManager.default.currentDirectoryPath)
var stages: URL?
for _ in 0..<6 {
    let candidate = directory.appending(path: "stages/test")
    if FileManager.default.fileExists(atPath: candidate.path) {
        stages = candidate
        break
    }
    directory = directory.deletingLastPathComponent()
}
guard let stages else {
    print("can't find stages/test above \(FileManager.default.currentDirectoryPath)")
    exit(2)
}
let replays = stages.appending(path: "replays")
let files = ((try? FileManager.default.contentsOfDirectory(at: replays, includingPropertiesForKeys: nil)) ?? [])
    .filter { $0.pathExtension == "json" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }

var failures = 0
for url in files {
    let name = url.lastPathComponent
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
        print("FAIL \(name): can't read it")
        failures += 1
        continue
    }
    if mode == "check" {
        switch GoldenReplays.check(text, stagesDirectory: stages).check {
        case .matches: print("ok   \(name)")
        case .notRecorded:
            print("NEW  \(name): no expected result yet (run with record)")
            failures += 1
        case .differs(let diffs):
            print("DIFF \(name):")
            diffs.forEach { print("       \($0)") }
            failures += 1
        case .failed(let why):
            print("FAIL \(name): \(why)")
            failures += 1
        }
    } else {
        switch GoldenReplays.record(text, stagesDirectory: stages) {
        case .keep: print("ok   \(name): unchanged")
        case .record(let updated):
            do {
                try updated.write(to: url, atomically: true, encoding: .utf8)
                print("REC  \(name): recorded for simulation version \(SimulationVersion.current)")
            } catch {
                print("FAIL \(name): can't write it: \(error)")
                failures += 1
            }
        case .refuse(let why):
            print("NO   \(name): \(why)")
            failures += 1
        }
    }
}
print("\(files.count) replay files, \(failures) problems")
exit(failures == 0 ? 0 : 1)
