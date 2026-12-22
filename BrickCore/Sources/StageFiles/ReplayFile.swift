import BrickCore
import Foundation

/// What a golden replay is expected to produce. Written into the replay file
/// so a change shows up in a diff: the final board is in cell codes.
public struct ReplayExpectation: Hashable, Sendable {
    /// "won", "lost", or "aiming" (the aims ran out first).
    public var outcome: String
    public var turns: Int
    public var logEntries: Int
    /// The log fingerprint as 16 hex digits.
    public var fingerprint: String
    public var lineCounter: Int
    public var volleySize: Int
    /// The final board, one line of cell codes per row, top row first.
    public var board: [String]

    public init(outcome: String, turns: Int, logEntries: Int, fingerprint: String, lineCounter: Int,
                volleySize: Int, board: [String]) {
        self.outcome = outcome
        self.turns = turns
        self.logEntries = logEntries
        self.fingerprint = fingerprint
        self.lineCounter = lineCounter
        self.volleySize = volleySize
        self.board = board
    }

    public init(_ result: ReplayResult) {
        let outcome = switch result.outcome {
        case .won: "won"
        case .lost: "lost"
        case .aiming: "aiming"
        case .volley: preconditionFailure("a replay can't end mid-volley")
        }
        let board = result.board
        let lines = (1...board.rows).map { row in
            (1...board.columns).map { CellCode.code(for: board[row, $0])! }.joined(separator: " ")
        }
        self.init(outcome: outcome, turns: result.turnsPlayed, logEntries: result.logEntries,
                  fingerprint: Fingerprint.hex(result.fingerprint), lineCounter: result.lineCounter,
                  volleySize: result.volleySize, board: lines)
    }

    /// The fields that differ from `actual`, each as "field: expected X, got Y".
    public func differences(from actual: ReplayExpectation) -> [String] {
        var out: [String] = []
        func compare<T: Equatable>(_ name: String, _ a: T, _ b: T) {
            if a != b { out.append("\(name): expected \(a), got \(b)") }
        }
        compare("outcome", outcome, actual.outcome)
        compare("turns", turns, actual.turns)
        compare("logEntries", logEntries, actual.logEntries)
        compare("fingerprint", fingerprint, actual.fingerprint)
        compare("lineCounter", lineCounter, actual.lineCounter)
        compare("volleySize", volleySize, actual.volleySize)
        for (i, (a, b)) in zip(board, actual.board).enumerated() where a != b {
            out.append("board row \(i + 1): expected \"\(a)\", got \"\(b)\"")
        }
        if board.count != actual.board.count { out.append("board rows: expected \(board.count), got \(actual.board.count)") }
        return out
    }
}

/// A replay file: a replay, and optionally what it is expected to produce.
public struct ReplayFile: Hashable, Sendable {
    public var replay: Replay
    public var expected: ReplayExpectation?

    public init(replay: Replay, expected: ReplayExpectation?) {
        self.replay = replay
        self.expected = expected
    }

    static let fields = ["stage", "layoutVersion", "simulationVersion", "seed", "aims", "expected"]
    static let expectedFields = ["outcome", "turns", "logEntries", "fingerprint", "lineCounter", "volleySize", "board"]

    /// Reads a replay file, or returns every problem found.
    public static func decode(_ text: String) -> Result<ReplayFile, StageFile.Problems> {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return .failure(.init(list: [.notJSON])) }
        guard let object = json as? [String: Any] else { return .failure(.init(list: [.notAnObject])) }
        var problems: [StageFile.Problem] = []
        let top = Fields(object, prefix: "", known: fields, problems: &problems)

        let stage = top.string("stage", &problems)
        let layoutVersion = top.integer("layoutVersion", &problems)
        let simulationVersion = top.integer("simulationVersion", &problems)
        let seed = top.integer("seed", &problems)
        let aims = top.integers("aims", &problems)

        var expected: ReplayExpectation?
        if let raw = object["expected"] {
            if let inner = raw as? [String: Any] {
                let e = Fields(inner, prefix: "expected.", known: expectedFields, problems: &problems)
                let outcome = e.string("outcome", &problems)
                if let outcome, !["won", "lost", "aiming"].contains(outcome) {
                    problems.append(.wrongType(field: "expected.outcome", expected: "\"won\", \"lost\" or \"aiming\""))
                }
                let fingerprint = e.string("fingerprint", &problems)
                if let fingerprint, fingerprint.count != 16 || !fingerprint.allSatisfy({ "0123456789abcdef".contains($0) }) {
                    problems.append(.wrongType(field: "expected.fingerprint", expected: "16 lowercase hex digits"))
                }
                if let outcome, let turns = e.integer("turns", &problems), let entries = e.integer("logEntries", &problems),
                   let fingerprint, let lines = e.integer("lineCounter", &problems),
                   let volley = e.integer("volleySize", &problems), let board = e.strings("board", &problems) {
                    expected = ReplayExpectation(outcome: outcome, turns: turns, logEntries: entries, fingerprint: fingerprint,
                                                 lineCounter: lines, volleySize: volley, board: board)
                }
            } else {
                problems.append(.wrongType(field: "expected", expected: "an object"))
            }
        }
        if let seed, seed < 0 { problems.append(.wrongType(field: "seed", expected: "a whole number from 0")) }

        guard problems.isEmpty, let stage, let layoutVersion, let simulationVersion, let seed, let aims else {
            return .failure(.init(list: problems))
        }
        let replay = Replay(stageName: stage, layoutVersion: layoutVersion, simulationVersion: simulationVersion,
                            seed: UInt64(seed), aims: aims)
        return .success(ReplayFile(replay: replay, expected: expected))
    }

    /// Writes a replay file in its canonical form.
    public static func encode(_ file: ReplayFile) -> String {
        let r = file.replay
        var text = """
        {
          "stage": \(StageFile.quoted(r.stageName)),
          "layoutVersion": \(r.layoutVersion),
          "simulationVersion": \(r.simulationVersion),
          "seed": \(r.seed),
          "aims": [\(r.aims.map(String.init).joined(separator: ", "))]
        """
        if let e = file.expected {
            text += """
            ,
              "expected": {
                "outcome": \(StageFile.quoted(e.outcome)),
                "turns": \(e.turns),
                "logEntries": \(e.logEntries),
                "fingerprint": \(StageFile.quoted(e.fingerprint)),
                "lineCounter": \(e.lineCounter),
                "volleySize": \(e.volleySize),
                "board": [
            \(e.board.map { "      \(StageFile.quoted($0))" }.joined(separator: ",\n"))
                ]
              }
            """
        }
        return text + "\n}\n"
    }
}

/// Reading typed fields out of a JSON object, collecting problems.
struct Fields {
    let object: [String: Any]
    let prefix: String

    init(_ object: [String: Any], prefix: String, known: [String], problems: inout [StageFile.Problem]) {
        self.object = object
        self.prefix = prefix
        for key in object.keys.sorted() where !known.contains(key) {
            problems.append(.unknownField(prefix + key))
        }
    }

    func raw(_ field: String, _ problems: inout [StageFile.Problem]) -> Any? {
        guard let value = object[field] else {
            problems.append(.missingField(prefix + field))
            return nil
        }
        return value
    }

    func string(_ field: String, _ problems: inout [StageFile.Problem]) -> String? {
        guard let value = raw(field, &problems) else { return nil }
        guard let s = value as? String else {
            problems.append(.wrongType(field: prefix + field, expected: "a string"))
            return nil
        }
        return s
    }

    static func wholeNumber(_ value: Any) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
              n.doubleValue == Double(n.int64Value) else { return nil }
        return Int(n.int64Value)
    }

    func integer(_ field: String, _ problems: inout [StageFile.Problem]) -> Int? {
        guard let value = raw(field, &problems) else { return nil }
        guard let n = Self.wholeNumber(value) else {
            problems.append(.wrongType(field: prefix + field, expected: "a whole number"))
            return nil
        }
        return n
    }

    func integers(_ field: String, _ problems: inout [StageFile.Problem]) -> [Int]? {
        guard let value = raw(field, &problems) else { return nil }
        guard let list = value as? [Any], case let numbers = list.compactMap(Self.wholeNumber), numbers.count == list.count else {
            problems.append(.wrongType(field: prefix + field, expected: "a list of whole numbers"))
            return nil
        }
        return numbers
    }

    func strings(_ field: String, _ problems: inout [StageFile.Problem]) -> [String]? {
        guard let value = raw(field, &problems) else { return nil }
        guard let list = value as? [String] else {
            problems.append(.wrongType(field: prefix + field, expected: "a list of strings"))
            return nil
        }
        return list
    }
}

/// Checking and recording golden replays, shared by the tests and the
/// `golden-replays` command.
public enum GoldenReplays {
    /// The outcome of checking one replay file.
    public enum Check: Hashable, Sendable {
        case matches
        /// The file has no expected result yet.
        case notRecorded
        case differs([String])
        /// The file couldn't be read or run.
        case failed(String)
    }

    /// Runs a replay file against its stage (in `stagesDirectory`) and compares
    /// with the expected result.
    public static func check(_ text: String, stagesDirectory: URL) -> (file: ReplayFile?, actual: ReplayExpectation?, check: Check) {
        let file: ReplayFile
        switch ReplayFile.decode(text) {
        case .success(let f): file = f
        case .failure(let p): return (nil, nil, .failed(p.list.map(\.description).joined(separator: "; ")))
        }
        let actual: ReplayExpectation
        do {
            actual = try run(file.replay, stagesDirectory: stagesDirectory)
        } catch {
            return (file, nil, .failed("\(error)"))
        }
        guard let expected = file.expected else { return (file, actual, .notRecorded) }
        let diffs = expected.differences(from: actual)
        return (file, actual, diffs.isEmpty ? .matches : .differs(diffs))
    }

    public struct RunFailure: Error, CustomStringConvertible {
        public var description: String
    }

    /// Loads the replay's stage and runs it.
    public static func run(_ replay: Replay, stagesDirectory: URL) throws -> ReplayExpectation {
        let url = stagesDirectory.appending(path: "\(replay.stageName).json")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw RunFailure(description: "can't read stage \(url.path)")
        }
        switch StageFile.decode(text) {
        case .failure(let p):
            throw RunFailure(description: "stage \(replay.stageName): \(p.list.map(\.description).joined(separator: "; "))")
        case .success(let stage):
            do {
                return ReplayExpectation(try replay.run(on: stage.layout))
            } catch {
                throw RunFailure(description: "replay: \(error)")
            }
        }
    }

    /// What recording a replay file should do, under the rule that an existing
    /// expected result is only replaced when the simulation version has moved
    /// on: re-recording goes with a version bump, and you describe the change in
    /// the commit message.
    public enum RecordDecision: Hashable, Sendable {
        case record(String)
        case keep
        case refuse(String)
    }

    public static func record(_ text: String, stagesDirectory: URL) -> RecordDecision {
        guard case .success(var file) = ReplayFile.decode(text) else {
            return .refuse("the replay file doesn't load")
        }
        let versionMoved = file.replay.simulationVersion != SimulationVersion.current
        if file.expected != nil && !versionMoved {
            let (_, _, check) = check(text, stagesDirectory: stagesDirectory)
            switch check {
            case .matches: return .keep
            case .differs(let diffs):
                return .refuse("its expected result no longer matches, and the simulation version hasn't changed. "
                    + "Either this is a regression to fix, or the physics changed on purpose and "
                    + "SimulationVersion.current must be bumped first. Differences: " + diffs.joined(separator: "; "))
            case .failed(let why): return .refuse(why)
            case .notRecorded: return .refuse("unexpected")
            }
        }
        file.replay.simulationVersion = SimulationVersion.current
        do {
            file.expected = try run(file.replay, stagesDirectory: stagesDirectory)
        } catch {
            return .refuse("\(error)")
        }
        return .record(ReplayFile.encode(file))
    }
}
