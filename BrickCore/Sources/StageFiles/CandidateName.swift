/// A generated candidate's name: its stage, its rank among that stage's
/// candidates (pick 1 is the bot's favorite), and the seed it came from, as in
/// `stage-03-pick-1-seed-17`. The seed keeps a regenerated candidate from ever
/// taking an old candidate's mark.
public struct CandidateName: Hashable, Sendable {
    public var stage: Int
    public var pick: Int
    public var seed: UInt64

    public init(stage: Int, pick: Int, seed: UInt64) {
        self.stage = stage
        self.pick = pick
        self.seed = seed
    }

    /// Reads a candidate name, or nil if `name` isn't one.
    public init?(_ name: String) {
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 6, parts[0] == "stage", parts[2] == "pick", parts[4] == "seed",
              let stage = Int(parts[1]), let pick = Int(parts[3]), let seed = UInt64(parts[5]) else { return nil }
        self.init(stage: stage, pick: pick, seed: seed)
    }

    public var text: String {
        "stage-\(stage < 10 ? "0" : "")\(stage)-pick-\(pick)-seed-\(seed)"
    }
}

extension CandidateMarks {
    /// Marks pick 1 of each stage in `stages` as keep, without playing it
    /// (the app offers this for stages 1 to 3, the first subway line). Other
    /// candidates and their marks are left alone.
    public mutating func acceptTopPicks(of candidates: [StageFileContents], stages: ClosedRange<Int>) {
        for stage in candidates {
            guard let name = CandidateName(stage.name), name.pick == 1, stages.contains(name.stage) else { continue }
            set(.keep, for: stage.name, layoutVersion: stage.layout.layoutVersion)
        }
    }
}
