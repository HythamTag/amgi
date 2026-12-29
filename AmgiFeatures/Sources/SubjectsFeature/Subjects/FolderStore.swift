//
//  FolderStore.swift
//  SubjectsFeature
//

package import AnkiKit
package import AppCore
package import DecksFeature
package import Foundation
package import Observation
package import Theme

/// The folders with their settings, for every screen that shows them. What
/// changes a folder goes through here, so that no list shows an old name.
@Observable @MainActor
package final class FolderStore {
    enum Naming: Equatable {
        case new
        case rename(Subject)
    }

    /// All folders, also those that were put away.
    package private(set) var subjects: [Subject] = []
    package var active: [Subject] { subjects.filter { settings[$0.id]?.putAway == nil } }
    package var putAway: [Subject] { subjects.filter { settings[$0.id]?.putAway != nil } }
    /// Quick notes that wait for a folder, the newest first.
    private(set) var unsorted: [SubjectFile] = []
    package var unsortedCount: Int { unsorted.count }
    private(set) var settings: [Subject.ID: SubjectSettings] = [:]
    /// What was deleted in the last 30 days, the newest first.
    private(set) var trash: [TrashItem] = []
    package var trashCount: Int { trash.count }
    let files: SubjectFiles
    let recent: RecentFiles
    /// What someone wants to do on which day.
    package let plan: PlanStore

    /// What just happened, and perhaps a way back.
    struct Note: Equatable {
        let id = UUID()
        let text: String
        var undo: (@MainActor () -> Void)?

        static func == (a: Note, b: Note) -> Bool { a.id == b.id }
    }

    var note: Note?

    /// What someone wants to make in a folder that opens now.
    struct Wish: Equatable {
        enum Kind: Equatable {
            case documents, notebook(NotebookKind)
            /// What another app gave is there now.
            case added(Added)
        }

        let folder: Subject.ID
        let kind: Kind
    }

    var wish: Wish?

    /// Counts the files that went to another folder.
    private(set) var moves = 0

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
            found.forEach { giveColour(to: $0) }
            subjects = found
            unsorted = files.unsortedFiles()
            trash = files.dropOldTrash()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Every folder has its own colour from the start, so that it is known
    /// without reading.
    private func giveColour(to subject: Subject) {
        guard settings[subject.id]?.colorName == nil else { return }
        let used = settings.values.compactMap(\.colorName)
        func times(_ tint: FolderTint) -> Int { used.count { $0 == tint.rawValue } }
        guard let next = FolderTint.covers.min(by: { times($0) < times($1) }) else { return }
        settings[subject.id, default: SubjectSettings()].colorName = next.rawValue
        // Without this it could be another colour next time. Then it still works.
        if let settings = settings[subject.id], files.canChangeSettings(of: subject) { try? files.save(settings, of: subject) }
    }

    func settings(of subject: Subject) -> SubjectSettings { settings[subject.id] ?? SubjectSettings() }
    package func tint(of subject: Subject) -> FolderTint { settings(of: subject).tint }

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

    /// Every place where a document can be.
    var places: [Subject] { subjects + [files.unsorted] }

    // MARK: Files

    /// It stays in the list of the last files, and in the plan.
    func move(_ file: SubjectFile, from: Subject, to: Subject) throws -> SubjectFile {
        let new = try files.move(file, from: from, to: to)
        try files.takeLinks(to: new, from: from, to: to)
        recent.moved(file, in: from, to: new, in: to)
        plan.change { $0.move(file, in: from, to: new, in: to) }
        know([new], in: to)
        moves += 1
        return new
    }

    @discardableResult
    func rename(_ file: SubjectFile, to name: String, of subject: Subject) throws -> SubjectFile {
        let new = try files.rename(file, to: name, of: subject)
        recent.moved(file, in: subject, to: new, in: subject)
        plan.change { $0.move(file, in: subject, to: new, in: subject) }
        if settings(of: subject).lectures != nil { change(subject) { $0.lectures?.rename(file.id, to: new.id) } }
        return new
    }

    /// A map without a name takes the one of its middle box. Only after it was
    /// closed: nothing may be saved under the old name any more.
    func nameByItself(_ model: DocumentModel, in subject: Subject) {
        let file = model.file
        guard let title = model.nameOfMap, title != file.name, model.map?.pen.reading.isEmpty != false,
              FileManager.default.fileExists(atPath: file.url.path) else { return }
        model.save()
        let free = SubjectFiles.freeURL(title, file.url.pathExtension, in: file.url.deletingLastPathComponent())
        guard let new = try? rename(file, to: free.deletingPathExtension().lastPathComponent, of: subject) else { return }
        model.moved(to: new, files.writing(on: new, of: subject))
    }

    /// The new version is the document now, for the plan and the last files too.
    /// - Parameter leaving: old pages whose writing stays where it is.
    func replace(_ version: NewVersion, _ changes: VersionChanges, leaving: Set<Int>, of subject: Subject) async throws {
        let pages = changes.pages
        let now = try await files.replace(version, pages: pages, leaving: leaving, in: subject)
        recent.moved(version.old, in: subject, to: now.new, in: subject)
        plan.change { $0.replace(version, with: now.new, pages: pages, in: subject) }
        know([version.new, now.new], in: subject)
        note = Note(text: L("“\(now.new.name)” is the new version. The old one is in “Old Versions”."))
        moves += 1
    }

    // MARK: Lectures to come

    /// The files that are here now are no news any more.
    func setLectures(_ lectures: ComingLectures, of subject: Subject) {
        var lectures = lectures
        let isFirst = settings(of: subject).lectures.map { $0.left == 0 } ?? true
        if isFirst { lectures.known.formUnion(files.contents(of: subject).documents.map(\.id)) }
        change(subject) { $0.lectures = lectures }
    }

    /// These files are no lectures.
    func know(_ new: [SubjectFile], in subject: Subject) {
        guard settings(of: subject).lectures != nil else { return }
        change(subject) { $0.lectures?.known.formUnion(new.map(\.id)) }
    }

    /// Those that the folder of this deck still waits for.
    package func lectures(of deck: DeckInfo) -> ComingLectures? {
        folder(of: deck).flatMap { $0.isWhole ? $0.settings.lectures : nil }
    }

    /// `nil` for a deck that is not the one of a folder.
    package func setLectures(of deck: DeckInfo) -> ((ComingLectures) -> Void)? {
        guard let folder = folder(of: deck), folder.isWhole else { return nil }
        return { [weak self] in self?.setLectures($0, of: folder.subject) }
    }

    /// Changes when a plan needs new numbers.
    package var lecturesKey: [Subject.ID: ComingLectures] {
        settings.compactMapValues(\.lectures).mapValues {
            var lectures = $0
            lectures.known = []
            return lectures
        }
    }

    // MARK: Decks of folders

    /// The folder whose deck this is, or that holds it.
    func subject(ofDeckNamed name: String) -> Subject? { folder(of: DeckInfo(id: DeckID(0), name: name))?.subject }

    /// The exam of the folder whose deck this is, or that holds it.
    package func exam(of deck: DeckInfo) -> Date? { folder(of: deck)?.settings.examDate }

    package func tint(of deck: DeckInfo) -> FolderTint? { folder(of: deck)?.settings.tint }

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

    package var reminderExams: [ReminderExam] {
        subjects.compactMap { subject in
            settings[subject.id].flatMap { $0.putAway == nil ? $0.examDate : nil }.map { ReminderExam(subject: subject.name, day: StudyDay($0)) }
        }
    }
    package var examDays: [StudyDay] { active.compactMap { settings[$0.id]?.examDate }.map { StudyDay($0) } }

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

    // MARK: Trash

    /// - Returns: whether it is in the trash now.
    @discardableResult
    func delete(_ file: SubjectFile, of subject: Subject) -> Bool {
        let tasks = plan.plan.tasks(with: file, in: subject)
        return toTrash(tasks) { try files.trash(file, of: subject, tasks: tasks) }
    }

    func delete(_ subject: Subject) {
        let tasks = plan.plan.tasks(in: subject.id)
        toTrash(tasks) { try files.trash(subject, tasks: tasks) }
    }

    @discardableResult
    private func toTrash(_ tasks: [PlanTask], _ work: () throws -> TrashItem) -> Bool {
        defer { load() }
        do {
            let item = try work()
            plan.change { $0.remove(tasks) }
            note = Note(text: L("“\(item.name)” is in the Trash")) { [weak self] in self?.putBack(item) }
            moves += 1
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func putBack(_ item: TrashItem) {
        do {
            var tasks = item.tasks
            switch try files.putBack(item) {
            case .folder(let subject):
                for index in tasks.indices {
                    tasks[index].subject = subject.id
                    if tasks[index].source?.subject == item.from { tasks[index].source?.subject = subject.id }
                }
                note = Note(text: L("“\(subject.name)” is back"))
            case .file(let file, let subject):
                for index in tasks.indices {
                    tasks[index].subject = subject.id
                    tasks[index].source?.subject = subject.id
                    tasks[index].source?.file = file.id
                    tasks[index].source?.name = file.name
                }
                know([file], in: subject)
                note = Note(text: subject == files.unsorted && item.from != subject.id
                    ? L("“\(file.name)” is back, without a folder: “\(item.from)” is gone") : L("“\(file.name)” is back in “\(subject.name)”"))
            }
            plan.change { plan in tasks.forEach { plan.set($0) } }
            moves += 1
        } catch {
            self.error = error.localizedDescription
        }
        load()
    }

    func deleteForGood(_ items: [TrashItem]) {
        do {
            for item in items { try files.deleteForGood(item) }
        } catch {
            self.error = error.localizedDescription
        }
        trash = files.trashItems()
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
    func moved(_ file: SubjectFile, in from: Subject, to new: SubjectFile, in to: Subject) {
        let old = Entry(folder: from.id, file: file.id)
        save(entries.map { $0 == old ? Entry(folder: to.id, file: new.id) : $0 })
    }

    private func save(_ entries: [Entry]) {
        defaults.set(try? JSONEncoder().encode(Array(entries.prefix(Self.limit))), forKey: Self.key)
    }
}
