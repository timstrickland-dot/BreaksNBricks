import BrickCore
import Foundation

/// A stage as stored in a file: its name and its layout.
public struct StageFileContents: Hashable, Sendable {
    public var name: String
    public var layout: Layout

    public init(name: String, layout: Layout) {
        self.name = name
        self.layout = layout
    }
}

/// Reading and writing stage files. The format is described in
/// `docs/stage-file-format.md`.
///
/// A stage file is a JSON object. Each line of the board is one string of cell
/// codes separated by spaces (`CellCode`), so the file reads like the board.
/// Starting lines are listed top to bottom and fill the playable rows from the
/// top down; the line sequence is in spawn order, first entry first.
public enum StageFile {
    /// The fields of a stage file, in the order they are written.
    static let fields = ["name", "schemaVersion", "simulationVersion", "layoutVersion",
                         "startingVolley", "rows", "columns", "startingLines", "lineSequence"]

    /// Something wrong with a stage file. All problems are reported together.
    public enum Problem: Hashable, Sendable, CustomStringConvertible {
        case notJSON
        case notAnObject
        /// The file couldn't be read as UTF-8 text.
        case unreadable
        /// The stage's `name` isn't its file name (without `.json`).
        case nameDoesNotMatchFile(name: String, file: String)
        case missingField(String)
        case wrongType(field: String, expected: String)
        case unknownField(String)
        /// A cell code that isn't valid. `line` and `cell` count from 1 within the list.
        case unknownCode(list: String, line: Int, cell: Int, code: String)
        /// A bomb written in the retired style (`Br30`), with the code to use instead (`*r30`).
        case retiredBombCode(list: String, line: Int, cell: Int, code: String, replacement: String)
        case simulationVersionMismatch(file: Int, current: Int)
        /// A problem with the layout itself (see `Layout.Problem`). Its line
        /// numbers count across the starting lines and then the line sequence.
        case layout(Layout.Problem)

        public var description: String {
            switch self {
            case .notJSON: "not valid JSON"
            case .notAnObject: "the file must be a JSON object"
            case .unreadable: "the file can't be read as text"
            case .nameDoesNotMatchFile(let name, let file): "the stage is named \"\(name)\" but the file is \"\(file).json\""
            case .missingField(let f): "missing field \"\(f)\""
            case .wrongType(let f, let expected): "field \"\(f)\" must be \(expected)"
            case .unknownField(let f): "unknown field \"\(f)\""
            case .unknownCode(let list, let line, let cell, let code): "\(list) line \(line), cell \(cell): unknown code \"\(code)\""
            case .retiredBombCode(let list, let line, let cell, let code, let replacement):
                "\(list) line \(line), cell \(cell): \"\(code)\" is the old bomb code; bombs are now written with *, so use \"\(replacement)\""
            case .simulationVersionMismatch(let file, let current):
                "made for simulation version \(file), but this build is version \(current)"
            case .layout(let p): "layout: \(p)"
            }
        }
    }

    /// Every problem found in a stage file, in the order found.
    public struct Problems: Error, Hashable, Sendable {
        public var list: [Problem]
    }

    /// Reads a stage file. Returns the stage, or every problem found.
    public static func decode(_ text: String) -> Result<StageFileContents, Problems> {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return .failure(Problems(list: [.notJSON])) }
        guard let object = json as? [String: Any] else { return .failure(Problems(list: [.notAnObject])) }

        var problems: [Problem] = []
        for key in object.keys.sorted() where !fields.contains(key) {
            problems.append(.unknownField(key))
        }

        func value<T>(_ field: String, as type: T.Type, described: String) -> T? {
            guard let raw = object[field] else {
                problems.append(.missingField(field))
                return nil
            }
            guard let typed = raw as? T else {
                problems.append(.wrongType(field: field, expected: described))
                return nil
            }
            return typed
        }
        func integer(_ field: String) -> Int? {
            // JSON numbers arrive as NSNumber; reject fractions and booleans.
            guard let number = value(field, as: NSNumber.self, described: "a whole number") else { return nil }
            guard CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue == Double(number.intValue) else {
                problems.append(.wrongType(field: field, expected: "a whole number"))
                return nil
            }
            return number.intValue
        }
        func lines(_ field: String) -> [Line]? {
            guard let strings = value(field, as: [String].self, described: "a list of strings") else { return nil }
            var result: [Line] = []
            var ok = true
            for (i, string) in strings.enumerated() {
                var line: Line = []
                for (j, code) in string.split(whereSeparator: \.isWhitespace).enumerated() {
                    if let cell = CellCode.cell(for: String(code)) {
                        line.append(cell)
                    } else if let replacement = CellCode.replacementForRetiredBombCode(String(code)) {
                        problems.append(.retiredBombCode(list: field, line: i + 1, cell: j + 1, code: String(code),
                                                         replacement: replacement))
                        ok = false
                    } else {
                        problems.append(.unknownCode(list: field, line: i + 1, cell: j + 1, code: String(code)))
                        ok = false
                    }
                }
                result.append(line)
            }
            return ok ? result : nil
        }

        let name = value("name", as: String.self, described: "a string")
        let schemaVersion = integer("schemaVersion")
        let simulationVersion = integer("simulationVersion")
        let layoutVersion = integer("layoutVersion")
        let startingVolley = integer("startingVolley")
        let rows = integer("rows")
        let columns = integer("columns")
        let startingLines = lines("startingLines")
        let lineSequence = lines("lineSequence")

        if let simulationVersion, simulationVersion != SimulationVersion.current {
            problems.append(.simulationVersionMismatch(file: simulationVersion, current: SimulationVersion.current))
        }

        guard problems.isEmpty, let name, let schemaVersion, let simulationVersion, let layoutVersion,
              let startingVolley, let rows, let columns, let startingLines, let lineSequence else {
            return .failure(Problems(list: problems))
        }
        let layout = Layout(schemaVersion: schemaVersion, simulationVersion: simulationVersion,
                            layoutVersion: layoutVersion, startingVolley: startingVolley, rows: rows, columns: columns,
                            startingLines: startingLines, lineSequence: lineSequence)
        let layoutProblems = layout.problems()
        guard layoutProblems.isEmpty else { return .failure(Problems(list: layoutProblems.map(Problem.layout))) }
        return .success(StageFileContents(name: name, layout: layout))
    }

    /// Writes a stage file in its one canonical form: fields in a fixed order,
    /// one board line per text line, codes padded to a common width so the
    /// columns line up. Decoding the result gives back the same stage.
    public static func encode(_ stage: StageFileContents) -> String {
        let layout = stage.layout
        let all = layout.startingLines + layout.lineSequence
        let codes = all.map { line in
            line.map { cell -> String in
                guard let code = CellCode.code(for: cell) else { preconditionFailure("no code for \(cell)") }
                return code
            }
        }
        let width = codes.joined().map(\.count).max() ?? 1
        func text(_ line: [String]) -> String {
            line.enumerated().map { i, code in
                i == line.count - 1 ? code : code.padding(toLength: width, withPad: " ", startingAt: 0)
            }.joined(separator: " ")
        }
        func list(_ lines: ArraySlice<[String]>) -> String {
            if lines.isEmpty { return "[]" }
            return "[\n" + lines.map { "    \"\(text($0))\"" }.joined(separator: ",\n") + "\n  ]"
        }
        let starting = codes[..<layout.startingLines.count]
        let sequence = codes[layout.startingLines.count...]
        return """
        {
          "name": \(quoted(stage.name)),
          "schemaVersion": \(layout.schemaVersion),
          "simulationVersion": \(layout.simulationVersion),
          "layoutVersion": \(layout.layoutVersion),
          "startingVolley": \(layout.startingVolley),
          "rows": \(layout.rows),
          "columns": \(layout.columns),
          "startingLines": \(list(starting)),
          "lineSequence": \(list(sequence))
        }

        """
    }

    /// A JSON string literal.
    static func quoted(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}
