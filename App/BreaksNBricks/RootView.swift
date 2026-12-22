import BrickCore
import StageFiles
import SwiftUI

/// The stage list, or the stage being played.
struct RootView: View {
    @State private var stages = BundledStages.library("game")
    #if DEBUG
    @State private var playing: StageFileContents? = LaunchArguments.instantVolleys
        ? BundledStages.library("test").stages.first { $0.name == "test-tiny" } : nil
    @State private var review = CandidateReview()
    @State private var advanced = BundledStages.library("advanced")
    @State private var testStages = BundledStages.library("test")
    #else
    @State private var playing: StageFileContents?
    #endif

    var body: some View {
        if let stage = playing {
            GameScreen(stage: stage, next: next(after: stage), onNext: { playing = $0 }, onExit: { playing = nil })
                .id(stage.name)
        } else {
            #if DEBUG
            StageListView(stages: stages, onPlay: { playing = $0 }, review: review, advanced: advanced, testStages: testStages)
            #else
            StageListView(stages: stages, onPlay: { playing = $0 })
            #endif
        }
    }

    /// The next stop in the same list (the stops, or the candidates), if any.
    private func next(after stage: StageFileContents) -> StageFileContents? {
        var lists = [stages.stages]
        #if DEBUG
        lists.append(testStages.stages)
        lists.append(review.library.stages)
        lists.append(advanced.stages)
        #endif
        for list in lists {
            if let i = list.firstIndex(where: { $0.name == stage.name }), i + 1 < list.count { return list[i + 1] }
        }
        return nil
    }
}
