//
//  FolderStore.swift
//  SubjectsFeature
//

package import AnkiKit
package import AppCore
package import Foundation
package import Observation
import Theme

/// The folders with their settings, for every screen that shows them. What
/// changes a folder goes through here, so that no list shows an old name.
@Observable @MainActor
package final class FolderStore {
    enum Naming: Equatable {
        case new
        case rename(Subject)
    }

    package private(set) var subjects: [Subject] = []
    private(set) var settings: [Subject.ID: SubjectSettings] = [:]
    let files: SubjectFiles
    let recent: RecentFiles
    /// What someone wants to do on which day.
    package let plan: PlanStore

    /// The questions that are open now; `folderQuestions` shows them.
    var naming: Naming?
    var nameField = ""
    var deleting: Subject?
    var datingExam: Subject?
    var error: String?

    package convenience init() {
        self.init(files: SubjectFiles(), recent: RecentFiles())
    }

    init(files: SubjectFiles, recent: RecentFiles) {
        self.files = files
        self.recent = recent
        plan = PlanStore(root: files.root)
    }

    /// Also after the Files app may have changed the folders.
    package func load() {
        plan.load()
        do {
            let found = try files.subjects()
            settings = Dictionary(uniqueKeysWithValues: found.map { ($0.id, files.settings(of: $0)) })
            subjects = found
        } catch {
            self.error = error.localizedDescription
        }
    }

    func settings(of subject: Subject) -> SubjectSettings { settings[subject.id] ?? SubjectSettings() }

    func change(_ subject: Subject, _ edit: (inout SubjectSettings) -> Void) {
        var new = settings(of: subject)
        edit(&new)
        do {
            try files.save(new, of: subject)
            settings[subject.id] = new
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Decks of folders

    /// The folder whose deck this is, or that holds it.
    func subject(ofDeckNamed name: String) -> Subject? { folder(of: DeckInfo(id: DeckID(0), name: name))?.subject }

    /// The exam of the folder whose deck this is, or that holds it.
    package func exam(of deck: DeckInfo) -> Date? { folder(of: deck)?.settings.examDate }

    /// The same, but not for a deck inside the deck of the folder: that one can
    /// have an exam of its own.
    package func ownExam(of deck: DeckInfo) -> Date? {
        folder(of: deck).flatMap { $0.isWhole ? $0.settings.examDate : nil }
    }

    /// Only the whole deck of a folder moves the exam of the folder.
    package func setExam(_ date: Date, of deck: DeckInfo) {
        guard let folder = folder(of: deck), folder.isWhole, folder.settings.examDate != date else { return }
        change(folder.subject) { $0.examDate = date }
    }

    private struct DeckFolder {
        let subject: Subject
        let settings: SubjectSettings
        /// The deck is all of the folder's cards, not a part of them.
        let isWhole: Bool

        /// The nearest folder wins, when one deck is inside another one.
        var nearness: Int { isWhole ? .max : settings.deckName?.count ?? 0 }
    }

    private func folder(of deck: DeckInfo) -> DeckFolder? {
        subjects.compactMap { subject -> DeckFolder? in
            let settings = settings(of: subject)
            let isWhole = settings.deckID == deck.id.rawValue || settings.deckName == deck.name
            let isInside = settings.deckName.map { deck.name.hasPrefix($0 + "::") } ?? false
            return isWhole || isInside ? DeckFolder(subject: subject, settings: settings, isWhole: isWhole) : nil
        }
        .max { $0.nearness < $1.nearness }
    }

    /// Changes when a folder gets another deck or exam.
    package var examPlansKey: [Subject.ID: Date] { settings.compactMapValues { $0.deckID == nil ? nil : $0.examDate } }

    package var examDays: [StudyDay] { settings.values.compactMap(\.examDate).map { StudyDay($0) } }

    // MARK: Questions

    package func startNew() {
        nameField = ""
        naming = .new
    }

    func startRenaming(_ subject: Subject) {
        nameField = subject.name
        naming = .rename(subject)
    }

    /// The folder with its new name, or `nil` when that did not work.
    func saveName(_ naming: Naming) -> Subject? {
        do {
            let saved: Subject
            switch naming {
            case .new: saved = try files.create(nameField)
            case .rename(let old):
                saved = try files.rename(old, to: nameField)
                recent.rename(folder: old.id, to: saved.id)
                plan.change { $0.rename(folder: old.id, to: saved.id) }
            }
            load()
            return subjects.first { $0.id == saved.id }
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func delete(_ subject: Subject) {
        do {
            try files.delete(subject)
            recent.remove(folder: subject.id)
            plan.change { $0.remove(folder: subject.id) }
        } catch {
            self.error = error.localizedDescription
        }
        load()
    }
}

/// The files that were opened last, newest first.
struct RecentFiles: @unchecked Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var folder: String
        var file: String
    }

    private static let key = "subjects.recentFiles"
    static let limit = 12
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var entries: [Entry] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    func opened(_ file: SubjectFile, in subject: Subject) {
        let entry = Entry(folder: subject.id, file: file.id)
        save([entry] + entries.filter { $0 != entry })
    }

    func rename(folder: String, to new: String) {
        save(entries.map { $0.folder == folder ? Entry(folder: new, file: $0.file) : $0 })
    }

    /// Its place in the list stays.
    func renamed(_ file: SubjectFile, to new: SubjectFile, in subject: Subject) {
        let old = Entry(folder: subject.id, file: file.id)
        save(entries.map { $0 == old ? Entry(folder: subject.id, file: new.id) : $0 })
    }

    func remove(folder: String) { save(entries.filter { $0.folder != folder }) }

    private func save(_ entries: [Entry]) {
        defaults.set(try? JSONEncoder().encode(Array(entries.prefix(Self.limit))), forKey: Self.key)
    }
}
