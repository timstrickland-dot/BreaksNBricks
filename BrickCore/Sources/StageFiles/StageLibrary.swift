import BrickCore
import Foundation

/// The stage files in one folder, each loaded or with its problems.
///
/// Used by the app at launch: a stage that doesn't load is kept with its
/// problems (for the debug screen) instead of crashing the app.
public struct StageLibrary: Sendable {
    public struct Entry: Sendable {
        /// The file name without `.json`.
        public var fileName: String
        public var result: Result<StageFileContents, StageFile.Problems>

        public var stage: StageFileContents? { try? result.get() }
        public var problems: [StageFile.Problem] {
            if case .failure(let p) = result { p.list } else { [] }
        }
    }

    /// Every `.json` file directly in the folder (not in subfolders), sorted by name.
    public var entries: [Entry]

    public var stages: [StageFileContents] { entries.compactMap(\.stage) }
    public var failures: [Entry] { entries.filter { $0.stage == nil } }

    /// Loads every stage file in `directory`. A missing folder gives an empty library.
    public init(directory: URL) {
        let urls = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        entries = urls.map { url in
            let fileName = url.deletingPathExtension().lastPathComponent
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                return Entry(fileName: fileName, result: .failure(.init(list: [.unreadable])))
            }
            switch StageFile.decode(text) {
            case .failure(let problems):
                return Entry(fileName: fileName, result: .failure(problems))
            case .success(let stage) where stage.name != fileName:
                // Replays find a stage by its name, so the file must be named after it.
                return Entry(fileName: fileName, result: .failure(.init(list: [.nameDoesNotMatchFile(name: stage.name, file: fileName)])))
            case .success(let stage):
                return Entry(fileName: fileName, result: .success(stage))
            }
        }
    }
}
