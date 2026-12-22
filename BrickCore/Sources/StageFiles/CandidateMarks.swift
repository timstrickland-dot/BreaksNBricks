import Foundation

/// Keep-or-reject marks on candidate stages. The review screen in Debug builds
/// saves its marks in this form and exports them as a file, a record of which
/// candidates to keep. No command-line tool reads the file.
///
/// The file is JSON: `{"marks": [{"stage": ..., "layoutVersion": ..., "mark": "keep" or "reject"}, ...]}`,
/// one entry per stage, sorted by stage name. A mark is for one version of a
/// stage: if the candidate is regenerated, its layout version changes and the
/// old mark no longer applies.
public struct CandidateMarks: Hashable, Sendable {
    public enum Mark: String, Hashable, Sendable {
        case keep, reject
    }

    public struct Entry: Hashable, Sendable {
        public var stage: String
        public var layoutVersion: Int
        public var mark: Mark
    }

    /// Sorted by stage name, one per stage.
    public private(set) var entries: [Entry] = []

    public init() {}

    /// The mark for a stage at a layout version, if any.
    public func mark(for stage: String, layoutVersion: Int) -> Mark? {
        entries.first { $0.stage == stage && $0.layoutVersion == layoutVersion }?.mark
    }

    /// Sets (or with nil, clears) a stage's mark.
    public mutating func set(_ mark: Mark?, for stage: String, layoutVersion: Int) {
        entries.removeAll { $0.stage == stage }
        if let mark { entries.append(Entry(stage: stage, layoutVersion: layoutVersion, mark: mark)) }
        entries.sort { $0.stage < $1.stage }
    }

    /// The marks file, in canonical form.
    public func encoded() -> String {
        if entries.isEmpty { return "{\n  \"marks\": []\n}\n" }
        let lines = entries.map {
            "    {\"stage\": \(StageFile.quoted($0.stage)), \"layoutVersion\": \($0.layoutVersion), \"mark\": \"\($0.mark.rawValue)\"}"
        }
        return "{\n  \"marks\": [\n" + lines.joined(separator: ",\n") + "\n  ]\n}\n"
    }

    /// Reads a marks file, or returns every problem found.
    public static func decode(_ text: String) -> Result<CandidateMarks, StageFile.Problems> {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return .failure(.init(list: [.notJSON])) }
        guard let object = json as? [String: Any] else { return .failure(.init(list: [.notAnObject])) }
        var problems: [StageFile.Problem] = []
        let top = Fields(object, prefix: "", known: ["marks"], problems: &problems)
        guard let raw = top.raw("marks", &problems) else { return .failure(.init(list: problems)) }
        guard let list = raw as? [[String: Any]] else {
            return .failure(.init(list: problems + [.wrongType(field: "marks", expected: "a list of objects")]))
        }
        var marks = CandidateMarks()
        for (i, item) in list.enumerated() {
            let fields = Fields(item, prefix: "marks[\(i)].", known: ["stage", "layoutVersion", "mark"], problems: &problems)
            let stage = fields.string("stage", &problems)
            let version = fields.integer("layoutVersion", &problems)
            let markText = fields.string("mark", &problems)
            let mark = markText.flatMap(Mark.init(rawValue:))
            if markText != nil && mark == nil {
                problems.append(.wrongType(field: "marks[\(i)].mark", expected: "\"keep\" or \"reject\""))
            }
            if let stage, let version, let mark { marks.set(mark, for: stage, layoutVersion: version) }
        }
        return problems.isEmpty ? .success(marks) : .failure(.init(list: problems))
    }
}
