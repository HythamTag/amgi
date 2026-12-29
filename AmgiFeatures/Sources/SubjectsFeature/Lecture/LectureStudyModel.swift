//
//  LectureStudyModel.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation

/// Everything that there is about one lecture, wherever it lies in the folder.
@Observable @MainActor
final class LectureStudyModel {
    let file: SubjectFile
    let subject: Subject
    let files: SubjectFiles

    /// Counted from zero, where it was closed.
    private(set) var page = 0
    private(set) var deck: DeckTreeNode?
    private(set) var videos: [LectureVideo] = []
    private(set) var notes = VideoNotes()
    private(set) var tests: [SelfTest] = []
    /// Its questions and worksheets.
    private(set) var sheets: [SubjectFile] = []
    let practice = PracticeModel()

    @ObservationIgnored @Dependency(\.collectionStore) private var collection

    init(file: SubjectFile, subject: Subject, files: SubjectFiles) {
        self.file = file
        self.subject = subject
        self.files = files
    }

    /// Exercises of old exams about it.
    var topics: [ExerciseTopic] { (practice.topics ?? []).filter { $0.isPart(of: file.name) } }

    /// Only once the exams are read too.
    var isEmpty: Bool { practice.topics != nil && topics.isEmpty && deck == nil && videos.isEmpty && tests.isEmpty && sheets.isEmpty }

    /// - Parameter isOpen: its other tests would need another file.
    func load(isOpen: Bool) async {
        let file = file, subject = subject, files = files, kin = LectureKin(file.name)
        let writing = files.writing(on: file, of: subject)
        page = writing.loadIndex().lastPage
        notes = writing.loadVideo()
        if let tree = try? await collection.tree() {
            deck = kin.deck(in: HomeNumbers.deck(of: files.settings(of: subject), in: tree))
        }
        videos = await files.videos(of: [file], in: subject)[file.id] ?? []
        let found = try? await backendOffload {
            let contents = files.contents(of: subject), maps = SubjectMaps(files: files, subject: subject)
            let map = isOpen ? nil : files.identity(of: file, in: subject).flatMap(maps.map(about:))
            return (all: contents.documents + contents.notebooks, map: map)
        }
        await practice.load(found?.all ?? [], of: subject, in: files)
        guard !Task.isCancelled, let loaded = practice.loaded else { return }
        let own = Set([file.id, found?.map?.id].compactMap(\.self))
        tests = loaded.tests.filter { own.contains($0.file.id) }
        sheets = loaded.sheets.filter { $0.id != file.id && kin.fits($0.name) }
        // This reads every sheet, so the rest is there before.
        await practice.loadTopics()
    }
}
