//
//  VideoShelf.swift
//  SubjectsFeature
//

import Foundation

extension VideoPile {
    /// What lies in the folder of a document, and in those that someone
    /// showed the app.
    @MainActor
    static func around(_ document: DocumentModel, folders: [URL]) async -> VideoPile {
        var places = folders.map { Place(url: $0) }
        if let own = document.subjectFolder { places.insert(Place(url: own, isSubject: true), at: 0) }
        return await found(document.subject, places)
    }

    /// A folder can hold thousands of files.
    @concurrent
    private static func found(_ subject: String, _ places: [Place]) async -> VideoPile { VideoPile(of: subject, in: places) }
}

extension DocumentModel {
    /// Whether there is something to watch. Then the button lies in the bar.
    func findVideos() async -> Bool {
        let notes = folder.loadVideo()
        if notes.last != nil || !notes.links.isEmpty { return true }
        let folders = VideoFolders().open()
        defer { withExtendedLifetime(folders) {} }
        return await !LectureVideos(for: file.name, in: .around(self, folders: folders.urls), notes: notes).videos.isEmpty
    }
}

extension SubjectFiles {
    /// The videos of each lecture of a folder.
    @concurrent
    func videos(of documents: [SubjectFile], in subject: Subject) async -> [SubjectFile.ID: [LectureVideo]] {
        let folders = VideoFolders().open()
        defer { withExtendedLifetime(folders) {} }
        let pile = VideoPile(of: subject.id, in: [.init(url: subject.url, isSubject: true)] + folders.urls.map { .init(url: $0) })
        var all: [SubjectFile.ID: [LectureVideo]] = [:], used: Set<LectureVideo.ID> = []
        // A worksheet has the number of its lecture. The videos belong to the
        // lecture then.
        let sheets = ExamSheets(documents)
        for file in documents.filter({ !sheets.isPractice($0) }) + documents.filter(sheets.isPractice) {
            let notes = writing(on: file, of: subject).loadVideo()
            let own = LectureVideos(for: file.name, in: pile, notes: notes).videos
            let mine = own.filter { used.insert($0.id).inserted || $0.isLink || notes.picked.contains($0.name) }
            if !mine.isEmpty { all[file.id] = mine }
        }
        return all
    }
}

/// Which video to begin with when a document opens.
struct VideoStart: Equatable {
    /// `nil` for the one that was watched last.
    var name: String?
    /// `nil` for where it stopped.
    var time: Double?
    /// Someone wants to add one.
    var isAdding = false
}
