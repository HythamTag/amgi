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
        /// Documents to read.
        var lectures: [SubjectFile] = []
        var bySheet: [SubjectFile.ID: [KeptTry]] = [:]
        var fromCards: [KeptTry] = []
        var tests: [SelfTest] = []

        /// Tries of a whole sheet.
        func tries(of sheet: SubjectFile) -> [KeptTry] { (bySheet[sheet.id] ?? []).filter { $0.exam.part == nil } }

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
    /// `nil` until all sheets are read.
    private(set) var topics: [ExerciseTopic]?
    /// What was read already, by file and the day it was changed.
    @ObservationIgnored private var outlines: [String: ExamOutline] = [:]

    /// Reads what the exercises of the sheets are about.
    func loadTopics() async {
        guard let sheets = loaded?.sheets else { return }
        var read: [(file: SubjectFile, outline: ExamOutline)] = []
        for sheet in sheets {
            let day = (try? sheet.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let key = "\(sheet.id) \(day?.timeIntervalSince1970 ?? 0)"
            var outline = outlines[key]
            if outline == nil { outline = await ExamPages.outline(of: sheet.url) }
            guard !Task.isCancelled, let outline else { return }
            outlines[key] = outline
            read.append((sheet, outline))
        }
        topics = ExerciseTopic.all(in: read)
    }

    /// Reading the tries of hundreds of sheets takes a moment.
    func load(_ files: [SubjectFile], of subject: Subject, in store: SubjectFiles) async {
        let documents = files.filter { $0.kind == nil }
        let found = try? await backendOffload {
            var loaded = Loaded()
            let known = ExamSheets(documents)
            loaded.sheets = known.sheets
            loaded.lectures = documents.filter { !known.isPractice($0) }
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
