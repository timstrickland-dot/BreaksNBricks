import BrickCore
import StageFiles
import SwiftUI

/// Player-facing names. Players only ever see stops named for their street
/// ("12th St"); "stage" is an internal word (UI doc, Oct 23). Street numbers
/// are ordinals: 1st, 2nd, 3rd, 4th.
enum StopName {
    /// "12th St" for a numbered stop: a shipped stage file named `stage-12`, or
    /// a candidate for stop 12. Anything else (the test stages) keeps its name.
    static func of(_ stageName: String) -> String {
        if let n = stopNumber(stageName) { return street(n) }
        return stageName
    }

    /// The stop's number: a candidate's stop, or `stage-NN`; nil for the test stages.
    static func stopNumber(_ stageName: String) -> Int? {
        if let candidate = CandidateName(stageName) { return candidate.stage }
        let parts = stageName.split(separator: "-")
        if parts.count == 2, parts[0] == "stage" { return Int(parts[1]) }
        return nil
    }

    /// The subway line a stop is on: v1's lines of 3, 3 and 4 stops, then (for
    /// advanced stops 11 to 20, Debug builds only) lines 4 and 5. The test
    /// stages are on line 1.
    static func subwayLine(of stageName: String) -> Int {
        switch stopNumber(stageName) ?? 1 {
        case ...3: 1
        case 4...6: 2
        case 7...10: 3
        case 11...15: 4
        default: 5
        }
    }

    static func street(_ number: Int) -> String { "\(ordinal(number)) St" }

    /// 1st, 2nd, 3rd, 4th ... 11th, 12th, 13th ... 21st, 22nd.
    static func ordinal(_ number: Int) -> String {
        let suffix = switch (number % 100, number % 10) {
        case (11...13, _): "th"
        case (_, 1): "st"
        case (_, 2): "nd"
        case (_, 3): "rd"
        default: "th"
        }
        return "\(number)\(suffix)"
    }
}

/// The bundled stage libraries, one per folder of stage files.
enum BundledStages {
    static func library(_ folder: String) -> StageLibrary {
        let root = Bundle.main.resourceURL ?? URL(filePath: "/")
        return StageLibrary(directory: root.appending(path: "stages/\(folder)"))
    }
}

/// A plain list of stops, standing in for the progress map (still to be built).
struct StageListView: View {
    let stages: StageLibrary
    let onPlay: (StageFileContents) -> Void
    #if DEBUG
    let review: CandidateReview
    let advanced: StageLibrary
    let testStages: StageLibrary
    #endif

    var body: some View {
        NavigationStack {
            List {
                Section("Stops") { // the frozen stops, in order
                    ForEach(stages.stages, id: \.name) { stage in
                        Button { onPlay(stage) } label: { StageRow(stage: stage) }
                            .accessibilityIdentifier("stage \(stage.name)")
                    }
                }
                #if DEBUG
                candidates
                advancedStops
                testStageList
                let failures = stages.failures + review.library.failures + advanced.failures + testStages.failures
                if !failures.isEmpty {
                    Section("Didn't load") {
                        ForEach(failures, id: \.fileName) { entry in
                            NavigationLink(entry.fileName) { ProblemsView(entry: entry) }
                        }
                    }
                }
                #endif
            }
            .navigationTitle("BreaksNBricks")
            #if DEBUG
            .toolbar {
                if !review.library.stages.isEmpty {
                    ShareLink(item: review.exportFile()) { Label("Export marks", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("exportMarks")
                }
            }
            #endif
        }
        .preferredColorScheme(.dark)
    }
}

#if DEBUG
extension StageListView {
    /// Candidate stages: play one, then swipe to mark it keep or reject.
    @ViewBuilder var candidates: some View {
        if !review.library.stages.isEmpty {
            Section {
                ForEach(review.library.stages, id: \.name) { stage in
                    Button { onPlay(stage) } label: {
                        HStack {
                            if let name = CandidateName(stage.name) {
                                CandidateRow(name: name, stage: stage)
                            } else {
                                StageRow(stage: stage)
                            }
                            MarkBadge(mark: review.mark(for: stage))
                        }
                    }
                    .accessibilityIdentifier("candidate \(stage.name)")
                    .swipeActions(edge: .trailing) {
                        Button("Reject") { review.set(.reject, for: stage) }.tint(.red)
                        Button("Keep") { review.set(.keep, for: stage) }.tint(.green)
                    }
                    .swipeActions(edge: .leading) {
                        Button("Clear") { review.set(nil, for: stage) }.tint(.gray)
                    }
                }
                if review.hasTopPicksToAccept {
                    Button("Accept top picks for 1 to 3") { review.acceptTopPicks() }
                        .accessibilityIdentifier("acceptTopPicks")
                }
            } header: {
                Text("Candidates (debug)")
            } footer: {
                Text("Pick 1 is the bot's favorite for each stage (the generator's report says why). "
                     + "Swipe left to keep or reject, right to clear. Export the marks from the top bar.")
            }
        }
    }
}

extension StageListView {
    /// The hand-written test stages, for Debug builds only.
    @ViewBuilder var testStageList: some View {
        if !testStages.stages.isEmpty {
            Section("Test stages (debug)") {
                ForEach(testStages.stages, id: \.name) { stage in
                    Button { onPlay(stage) } label: { StageRow(stage: stage) }
                        .accessibilityIdentifier("stage \(stage.name)")
                }
            }
        }
    }

    /// Advanced stages, if any are bundled: every one is open from the list,
    /// with no unlock order. Debug builds only.
    @ViewBuilder var advancedStops: some View {
        if !advanced.stages.isEmpty {
            Section {
                ForEach(advanced.stages, id: \.name) { stage in
                    Button { onPlay(stage) } label: {
                        if let name = CandidateName(stage.name) {
                            CandidateRow(name: name, stage: stage)
                        } else {
                            StageRow(stage: stage)
                        }
                    }
                    .accessibilityIdentifier("advanced \(stage.name)")
                }
            } header: {
                Text("Advanced (debug)")
            } footer: {
                Text("Every stop opens; stops 11 to 20 are the hard ones.")
            }
        }
    }
}

/// A generated candidate: "3rd St, pick 1", with its line count.
struct CandidateRow: View {
    let name: CandidateName
    let stage: StageFileContents

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(Color(Palette.line(StopName.subwayLine(of: stage.name)))).frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(StopName.street(name.stage)), pick \(name.pick)").font(.custom("HelveticaNeue-Bold", size: 17))
                Text("Subway line \(StopName.subwayLine(of: stage.name)), seed \(name.seed), \(stage.layout.totalLines) brick lines").font(.custom("HelveticaNeue", size: 13)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .foregroundStyle(.white)
    }
}

struct MarkBadge: View {
    let mark: CandidateMarks.Mark?

    var body: some View {
        switch mark {
        case .keep: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("keep")
        case .reject: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("reject")
        case nil: Image(systemName: "circle").foregroundStyle(.secondary).accessibilityLabel("not marked")
        }
    }
}
#endif

struct StageRow: View {
    let stage: StageFileContents

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(Color(Palette.line(StopName.subwayLine(of: stage.name)))).frame(width: 14, height: 14)
            Text(StopName.of(stage.name)).font(.custom("HelveticaNeue-Bold", size: 17))
            Spacer()
            Text("\(stage.layout.totalLines) lines").font(.custom("HelveticaNeue", size: 14)).foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
    }
}

/// Debug only: why a stage file didn't load.
struct ProblemsView: View {
    let entry: StageLibrary.Entry

    var body: some View {
        List(entry.problems, id: \.self) { problem in
            Text(problem.description).font(.system(.footnote, design: .monospaced))
        }
        .navigationTitle("\(entry.fileName).json")
    }
}
