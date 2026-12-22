// The Mac stage-generation tool (design doc pipeline):
//
//   swift run -c release stage-generator generate [--stages 1-10] [--candidates 5] [--first-seed 1]
//                                                 [--search-step 4] [--jobs N] [--earlier-keeps 1:1,2:1,3:2]
//
// --earlier-keeps lists stage:seed pairs kept before the generator changed.
// Each is built even if it is outside the first seeds, kept
// among its stage's two picks, and marked "Earlier keep" in the report.
//
// For each stage: builds candidates from the recipe and seeds, rejects any
// that fail the rule checks, plays the rest with every bot strategy (in
// parallel across the Mac's cores), ranks them, and writes the top two to
// stages/candidates/ for review, with stages/candidates/REPORT.md and a
// CSV of every candidate in stages/generated/report.csv. Old candidates in
// stages/candidates/ are replaced.

import BrickCore
import Foundation
import StageBot
import StageFiles
import StageGenerator

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

let options: [String: String] = {
    var arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.first == "generate" else {
        fail("usage: stage-generator generate [--stages 1-10] [--candidates 5] [--first-seed 1] [--search-step 4] [--jobs N] [--earlier-keeps 1:1,2:1,3:2]\n"
             + "note: generate deletes the .json files already in stages/candidates/ before it writes the new ones")
    }
    arguments.removeFirst()
    var parsed: [String: String] = [:]
    while arguments.count >= 2, arguments[0].hasPrefix("--") {
        parsed[String(arguments[0].dropFirst(2))] = arguments[1]
        arguments.removeFirst(2)
    }
    guard arguments.isEmpty else { fail("unexpected arguments: \(arguments)") }
    return parsed
}()

func number(_ key: String, _ fallback: Int) -> Int {
    guard let text = options[key] else { return fallback }
    guard let n = Int(text), n > 0 else { fail("--\(key) must be a positive number") }
    return n
}
let stageRange: ClosedRange<Int> = {
    let text = options["stages"] ?? "1-10"
    let ends = text.split(separator: "-").compactMap { Int($0) }
    guard (1...2).contains(ends.count), let low = ends.first, let high = ends.last, low <= high else { fail("--stages must look like 1-10 or 7") }
    return low...high
}()
let candidates = number("candidates", 5)
let firstSeed = UInt64(number("first-seed", 1))
let settings = EvaluationSettings(bot: BotSettings(searchStep: number("search-step", 4)))
let jobs = number("jobs", ProcessInfo.processInfo.activeProcessorCount)
let earlierKeeps: Set<Output.EarlierKeep> = Set((options["earlier-keeps"] ?? "").split(separator: ",").map { pair in
    let parts = pair.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { fail("--earlier-keeps must look like 1:1,2:1,3:2 (stage:seed)") }
    return Output.EarlierKeep(stage: parts[0], seed: UInt64(parts[1]))
})

// Find the repo's stages folder.
var directory = URL(filePath: FileManager.default.currentDirectoryPath)
var stagesFolder: URL?
for _ in 0..<6 {
    if FileManager.default.fileExists(atPath: directory.appending(path: "stages/recipes.json").path) {
        stagesFolder = directory.appending(path: "stages")
        break
    }
    directory = directory.deletingLastPathComponent()
}
guard let stages = stagesFolder else { fail("can't find stages/recipes.json above \(FileManager.default.currentDirectoryPath)") }

let book: RecipeBook
do { book = try RecipeBook.load(stages.appending(path: "recipes.json")) } catch { fail("can't read recipes: \(error)") }
guard book.problems().isEmpty else { fail("recipe problems:\n" + book.problems().joined(separator: "\n")) }

// Build candidates, skipping seeds whose stage fails the rule checks.
var work: [(recipe: Recipe, seed: UInt64)] = []
for stage in stageRange {
    guard let recipe = book.recipe(for: stage) else { fail("no recipe for stage \(stage)") }
    var seed = firstSeed
    var found = 0
    while found < candidates {
        let problems = LineBuilder.problems(LineBuilder.layout(for: recipe, seed: seed), recipe: recipe)
        if problems.isEmpty {
            work.append((recipe, seed))
            found += 1
        } else {
            print("stage \(stage) seed \(seed) rejected: \(problems.joined(separator: "; "))")
        }
        seed += 1
    }
}
for keep in earlierKeeps.sorted(by: { ($0.stage, $0.seed) < ($1.stage, $1.seed) }) where stageRange.contains(keep.stage) {
    guard let recipe = book.recipe(for: keep.stage) else { continue }
    if work.contains(where: { $0.recipe.stage == keep.stage && $0.seed == keep.seed }) { continue }
    let problems = LineBuilder.problems(LineBuilder.layout(for: recipe, seed: keep.seed), recipe: recipe)
    if problems.isEmpty { work.append((recipe, keep.seed)) } else { print("earlier keep stage \(keep.stage) seed \(keep.seed) fails the rule checks: \(problems.joined(separator: "; "))") }
}
print("playtesting \(work.count) candidates on \(jobs) cores...")
let clock = ContinuousClock()
let start = clock.now
let evaluations = await Evaluator.evaluate(work, settings: settings, maximumConcurrent: jobs)
print("done in \(clock.now - start)")

let ranked = Output.pinning(earlierKeeps, in: stageRange.map { stage in Ranking.ranked(evaluations.filter { $0.recipe.stage == stage }) })

// Replace the old candidates.
let candidatesFolder = stages.appending(path: "candidates")
try FileManager.default.createDirectory(at: candidatesFolder, withIntermediateDirectories: true)
for url in try FileManager.default.contentsOfDirectory(at: candidatesFolder, includingPropertiesForKeys: nil)
where url.pathExtension == "json" {
    try FileManager.default.removeItem(at: url)
}
for file in Output.candidateFiles(ranked) {
    try file.text.write(to: candidatesFolder.appending(path: "\(file.name).json"), atomically: true, encoding: .utf8)
}
try Output.report(ranked, settings: settings, earlierKeeps: earlierKeeps).write(to: candidatesFolder.appending(path: "REPORT.md"), atomically: true, encoding: .utf8)
let generated = stages.appending(path: "generated")
try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)
try Output.csv(ranked).write(to: generated.appending(path: "report.csv"), atomically: true, encoding: .utf8)
print("wrote \(Output.candidateFiles(ranked).count) candidates, candidates/REPORT.md and generated/report.csv")
