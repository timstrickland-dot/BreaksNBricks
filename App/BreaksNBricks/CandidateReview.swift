#if DEBUG
import Foundation
import Observation
import StageFiles

/// Debug builds only: candidate stages to review, and the reviewer's keep-or-reject
/// marks on them, saved on the device and exported as a file.
@Observable
final class CandidateReview {
    let library = BundledStages.library("candidates")
    private(set) var marks: CandidateMarks
    private static let key = "candidateMarks"

    init() {
        if let text = UserDefaults.standard.string(forKey: Self.key), case .success(let saved) = CandidateMarks.decode(text) {
            marks = saved
        } else {
            marks = CandidateMarks()
        }
    }

    func mark(for stage: StageFileContents) -> CandidateMarks.Mark? {
        marks.mark(for: stage.name, layoutVersion: stage.layout.layoutVersion)
    }

    func set(_ mark: CandidateMarks.Mark?, for stage: StageFileContents) {
        marks.set(mark, for: stage.name, layoutVersion: stage.layout.layoutVersion)
        UserDefaults.standard.set(marks.encoded(), forKey: Self.key)
    }

    /// The reviewer may accept the bot's top pick for the first subway
    /// line (stops 1 to 3 since v1 became 10 stops)
    /// without playing it.
    static let bulkAcceptStages = 1...3

    func acceptTopPicks() {
        marks.acceptTopPicks(of: library.stages, stages: Self.bulkAcceptStages)
        UserDefaults.standard.set(marks.encoded(), forKey: Self.key)
    }

    var hasTopPicksToAccept: Bool {
        library.stages.contains { CandidateName($0.name).map { $0.pick == 1 && Self.bulkAcceptStages.contains($0.stage) } ?? false }
    }

    /// The marks written to a file, for the share sheet.
    func exportFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "candidate-marks.json")
        try? marks.encoded().write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
#endif
