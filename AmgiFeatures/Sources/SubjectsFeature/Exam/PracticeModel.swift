//
//  PracticeModel.swift
//  SubjectsFeature
//

import AnkiBackend
import Foundation
import Observation

/// Everything of one folder that can be practised with.
@Observable @MainActor
final class PracticeModel {
    struct Loaded: Sendable {
        var sheets: [SubjectFile] = []
        /// Those with a solution.
        var solved: Set<SubjectFile.ID> = []
        var bySheet: [SubjectFile.ID: [KeptTry]] = [:]
        var fromCards: [KeptTry] = []
        var tests: [SelfTest] = []

        var all: [KeptTry] { (bySheet.values.flatMap(\.self) + fromCards).sorted { $0.exam.started > $1.exam.started } }

        /// As they lie in the folder: many lectures give their question sheet
        /// and their worksheet the same name.
        func groups(_ search: String) -> [(folder: String, sheets: [SubjectFile])] {
            let found = search.isEmpty ? sheets : sheets.filter { $0.name.localizedStandardContains(search) }
            return Dictionary(grouping: found, by: \.folder)
                .map { (folder: $0.key, sheets: $0.value) }
                .sorted { $0.folder.localizedStandardCompare($1.folder) == .orderedAscending }
        }
    }

    private(set) var loaded: Loaded?

    /// Reading the tries of hundreds of sheets takes a moment.
    func load(_ files: [SubjectFile], of subject: Subject, in store: SubjectFiles) async {
        let documents = files.filter { $0.kind == nil }
        let found = try? await backendOffload {
            var loaded = Loaded()
            let known = ExamSheets(documents)
            loaded.sheets = known.sheets
            loaded.solved = Set(known.sheets.filter { known.solution(for: $0) != nil }.map(\.id))
            // Any document can have been solved, whatever its name is.
            for file in documents {
                let tries = store.tries(of: file, in: subject)
                guard !tries.isEmpty else { continue }
                loaded.bySheet[file.id] = tries
                if !known.sheets.contains(file) { loaded.sheets.append(file) }
            }
            loaded.fromCards = store.cardExams(in: subject)
            loaded.tests = files.flatMap { file in
                let writing = store.writing(on: file, of: subject)
                return SelfTest.all(in: file, writing.loadIndex()) { writing.ink(.derivation($0)) != nil }
            }
            return loaded
        }
        if !Task.isCancelled { loaded = found ?? Loaded() }
    }
}
