// Times the simulation in a release build:
//
//   swift run -c release bench
//
// For each test stage it plays the golden "cycle" replay five times and
// reports the median: simulation ticks per second, ball-moves per second (one
// ball advanced by one tick), and the time per 100-ball volley. It also times
// the aim preview (one ball, no damage, up to 2,000 ticks) on each stage's
// opening board, since the game will run it on every drag.

import BrickCore
import Foundation
import StageFiles

var directory = URL(filePath: FileManager.default.currentDirectoryPath)
var stagesDirectory: URL?
for _ in 0..<6 {
    let candidate = directory.appending(path: "stages/test")
    if FileManager.default.fileExists(atPath: candidate.path) { stagesDirectory = candidate; break }
    directory = directory.deletingLastPathComponent()
}
guard let stages = stagesDirectory else { print("can't find stages/test"); exit(2) }

func seconds(_ d: Duration) -> Double {
    Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
}

func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

#if DEBUG
print("note: this is a debug build; run with -c release for real numbers")
#endif

let clock = ContinuousClock()
let names = ["test-bombs-rings", "test-squares", "test-tiny", "test-triangles"]
print("stage              volleys   ticks   ball-moves   time (ms)   ticks/s   ball-moves/s   ms per volley")
var totalTicks = 0, totalMoves = 0, totalTime = 0.0, totalVolleys = 0
for name in names {
    let stageText = try String(contentsOf: stages.appending(path: "\(name).json"), encoding: .utf8)
    guard case .success(let stage) = StageFile.decode(stageText),
          case .success(let replayFile) = ReplayFile.decode(try String(contentsOf: stages.appending(path: "replays/\(name)-cycle.json"), encoding: .utf8))
    else { print("can't load \(name)"); exit(2) }

    var times: [Double] = []
    var ticks = 0, moves = 0, volleys = 0
    for _ in 0..<5 {
        var play = StagePlay(layout: stage.layout)
        ticks = 0
        volleys = 0
        let start = clock.now
        for aim in replayFile.replay.aims where play.phase == .aiming {
            play.launch(aimIndex: aim)
            ticks += play.finishVolley()
            volleys += 1
        }
        times.append(seconds(clock.now - start))
        // Ball-moves, from the log: each ball moves every tick from its launch to its landing.
        var launched: [Int: Int] = [:]
        moves = 0
        for event in play.log {
            switch event {
            case .ballLaunched(let tick, let id): launched[id] = tick
            case .ball(.contact(let c)) where c.surfaces.contains(.floor):
                moves += c.tick - launched[c.ballID]! + 1
            default: break
            }
        }
    }
    let t = median(times)
    totalTicks += ticks; totalMoves += moves; totalTime += t; totalVolleys += volleys
    print((name.padding(toLength: 18, withPad: " ", startingAt: 0) + String(format: " %7d %7d %12d %11.1f %9.0f %14.0f %15.2f", volleys, ticks, moves,
                 t * 1000, Double(ticks) / t, Double(moves) / t, t * 1000 / Double(volleys))))
}
print("all".padding(toLength: 18, withPad: " ", startingAt: 0) + String(format: " %7d %7d %12d %11.1f %9.0f %14.0f %15.2f", totalVolleys, totalTicks, totalMoves,
             totalTime * 1000, Double(totalTicks) / totalTime, Double(totalMoves) / totalTime, totalTime * 1000 / Double(totalVolleys)))

print("")
print("aim preview on each opening board (one ball, up to 2,000 ticks), median of 50 runs over 7 aims")
let physics = BallPhysics()
for name in names {
    let stageText = try String(contentsOf: stages.appending(path: "\(name).json"), encoding: .utf8)
    guard case .success(let stage) = StageFile.decode(stageText) else { exit(2) }
    let board = Board(layout: stage.layout, constants: physics.constants)
    var times: [Double] = []
    var points = 0
    for run in 0..<50 {
        let aim = [100, 200, 300, 360, 420, 520, 620][run % 7]
        let start = clock.now
        let preview = physics.preview(aimIndex: aim, launchX: board.width / 2, board: board)
        times.append(seconds(clock.now - start))
        points += preview.points.count
    }
    print(name.padding(toLength: 18, withPad: " ", startingAt: 0) + String(format: " %8.3f ms per preview, %d path points on average",
                 median(times) * 1000, points / 50))
}
