import Testing
@testable import BrickCore
@testable import StageFiles

@Suite struct CandidateMarksTests {
    @Test func marksAreKeptOnePerStageSortedByName() {
        var marks = CandidateMarks()
        marks.set(.keep, for: "cand-b", layoutVersion: 1)
        marks.set(.reject, for: "cand-a", layoutVersion: 3)
        marks.set(.reject, for: "cand-b", layoutVersion: 1) // changing a mark replaces it
        #expect(marks.entries.map(\.stage) == ["cand-a", "cand-b"])
        #expect(marks.mark(for: "cand-b", layoutVersion: 1) == .reject)
        #expect(marks.mark(for: "cand-a", layoutVersion: 3) == .reject)
    }

    @Test func aMarkIsForOneLayoutVersion() {
        var marks = CandidateMarks()
        marks.set(.keep, for: "cand", layoutVersion: 1)
        #expect(marks.mark(for: "cand", layoutVersion: 2) == nil)
    }

    @Test func clearingAMarkRemovesIt() {
        var marks = CandidateMarks()
        marks.set(.keep, for: "cand", layoutVersion: 1)
        marks.set(nil, for: "cand", layoutVersion: 1)
        #expect(marks.entries.isEmpty)
    }

    @Test func theFileRoundTripsInCanonicalForm() throws {
        var marks = CandidateMarks()
        marks.set(.keep, for: "stage \"two\"", layoutVersion: 2)
        marks.set(.reject, for: "one", layoutVersion: 1)
        let text = marks.encoded()
        #expect(text == """
        {
          "marks": [
            {"stage": "one", "layoutVersion": 1, "mark": "reject"},
            {"stage": "stage \\"two\\"", "layoutVersion": 2, "mark": "keep"}
          ]
        }

        """)
        #expect(try CandidateMarks.decode(text).get() == marks)
        #expect(try CandidateMarks.decode(CandidateMarks().encoded()).get() == CandidateMarks())
    }

    @Test func badMarksFilesReportEveryProblem() {
        let text = #"{"marks": [{"stage": "a", "layoutVersion": 1, "mark": "maybe"}, {"stage": 3, "mark": "keep", "extra": 1}]}"#
        guard case .failure(let p) = CandidateMarks.decode(text) else {
            Issue.record("should not load")
            return
        }
        #expect(p.list == [
            .wrongType(field: "marks[0].mark", expected: "\"keep\" or \"reject\""),
            .unknownField("marks[1].extra"),
            .wrongType(field: "marks[1].stage", expected: "a string"),
            .missingField("marks[1].layoutVersion"),
        ])
    }

    @Test func acceptingTopPicksMarksOnlyPickOneOfTheChosenStages() {
        func stage(_ name: String) -> StageFileContents { StageFileContents(name: name, layout: Layout(startingLines: [], lineSequence: [])) }
        let candidates = ["stage-01-pick-1-seed-3", "stage-01-pick-2-seed-1", "stage-05-pick-1-seed-2",
                          "stage-06-pick-1-seed-4", "candidate-sample"].map(stage)
        var marks = CandidateMarks()
        marks.set(.reject, for: "stage-01-pick-2-seed-1", layoutVersion: 1)
        marks.acceptTopPicks(of: candidates, stages: 1...5)
        #expect(marks.entries.map(\.stage) == ["stage-01-pick-1-seed-3", "stage-01-pick-2-seed-1", "stage-05-pick-1-seed-2"])
        #expect(marks.mark(for: "stage-01-pick-1-seed-3", layoutVersion: 1) == .keep)
        #expect(marks.mark(for: "stage-01-pick-2-seed-1", layoutVersion: 1) == .reject) // left alone
        #expect(marks.mark(for: "stage-06-pick-1-seed-4", layoutVersion: 1) == nil)     // stage 6 needs playing
    }

    @Test func candidateNamesReadBack() {
        let name = CandidateName(stage: 3, pick: 1, seed: 17)
        #expect(name.text == "stage-03-pick-1-seed-17")
        #expect(CandidateName(name.text) == name)
        #expect(CandidateName("stage-12-pick-2-seed-40")?.stage == 12)
    }
}
