//
//  PlanTask.swift
//  SubjectsFeature
//

import AppCore
import DecksFeature
import Foundation
import Theme

/// Something to do on one day that is no card: read, solve, try an old exam.
struct PlanTask: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case read, solve, exam, other

        /// Written by a newer version: its words still say what to do.
        init(from decoder: any Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }

    let id: UUID
    var kind: Kind
    /// Their own words, such as "Exercise 2".
    var words: String
    /// The folder, as `Subject.id`.
    var subject: String?
    /// The document, at its first page.
    var source: PageItem.Source?
    /// Counted from zero. Only when not all of it is meant.
    var lastPage: Int?
    var day: StudyDay
    /// About how long it takes.
    var minutes: Int
    /// The day on which it was done.
    var done: StudyDay?

    init(
        id: UUID = UUID(), kind: Kind, words: String = "", subject: String? = nil,
        source: PageItem.Source? = nil, lastPage: Int? = nil, day: StudyDay, minutes: Int, done: StudyDay? = nil
    ) {
        self.id = id
        self.kind = kind
        self.words = words
        self.subject = subject
        self.source = source
        self.lastPage = lastPage
        self.day = day
        self.minutes = minutes
        self.done = done
    }

    var pages: ClosedRange<Int>? {
        guard let source, let lastPage, lastPage >= source.page else { return nil }
        return source.page...lastPage
    }

    var title: String {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name = source?.name else {
            if !words.isEmpty { return words }
            return kind == .exam ? L("Practice exam") : L("Something to do")
        }
        switch kind {
        case .read:
            guard let pages else { return L("Read \(name)") }
            return pages.count == 1
                ? L("Read \(name), page \(pages.lowerBound + 1)")
                : L("Read \(name), page \(pages.lowerBound + 1) to \(pages.upperBound + 1)")
        case .solve, .other: return words.isEmpty ? L("Solve \(name)") : "\(name), \(words)"
        case .exam: return words.isEmpty ? L("Practice exam: \(name)") : L("Practice exam: \(name), \(words)")
        }
    }
}

/// The plan that people make themselves. The one of the cards is in the
/// options of their decks.
struct StudyPlan: Codable, Equatable, Sendable {
    var tasks: [PlanTask] = []
    var days = StudyDays()

    init(tasks: [PlanTask] = [], days: StudyDays = StudyDays()) {
        self.tasks = tasks
        self.days = days
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tasks = try values.decodeIfPresent(Readable<PlanTask>.self, forKey: .tasks)?.elements ?? []
        days = try values.decodeIfPresent(StudyDays.self, forKey: .days) ?? StudyDays()
    }

    /// What is done stands below what is not.
    func tasks(on day: StudyDay) -> [PlanTask] {
        let all = tasks.filter { $0.day == day }
        return all.filter { $0.done == nil } + all.filter { $0.done != nil }
    }

    /// Not done, on a day that is over. The oldest first.
    func leftOver(on today: StudyDay) -> [PlanTask] {
        tasks.filter { $0.done == nil && $0.day < today }.sorted { $0.day < $1.day }
    }

    /// Still to do on that day.
    func minutes(on day: StudyDay) -> Int {
        tasks.filter { $0.day == day && $0.done == nil }.reduce(0) { $0 + $1.minutes }
    }

    mutating func set(_ task: PlanTask) {
        if let index = tasks.firstIndex(where: { $0.id == task.id }) { tasks[index] = task } else { tasks.append(task) }
    }

    mutating func move(_ ids: Set<UUID>, to day: StudyDay) {
        for index in tasks.indices where ids.contains(tasks[index].id) { tasks[index].day = day }
    }

    /// The names of folders are in the plan too.
    mutating func rename(folder old: String, to new: String) {
        for index in tasks.indices {
            if tasks[index].subject == old { tasks[index].subject = new }
            if tasks[index].source?.subject == old { tasks[index].source?.subject = new }
        }
    }

    /// A file got another name or another folder.
    mutating func move(_ file: SubjectFile, in from: Subject, to new: SubjectFile, in to: Subject) {
        for index in tasks.indices {
            guard let source = tasks[index].source, source.subject == from.id, source.file == file.id else { continue }
            tasks[index].source?.subject = to.id
            tasks[index].source?.file = new.id
            tasks[index].source?.name = new.name
            tasks[index].subject = to.id
        }
    }

    /// A new version took the place of a document. Its pages can have other
    /// numbers.
    mutating func replace(_ version: NewVersion, with new: SubjectFile, pages: [Int: Int], in subject: Subject) {
        for index in tasks.indices {
            guard var source = tasks[index].source, source.subject == subject.id, source.file == version.old.id else { continue }
            let part = tasks[index].pages.map { range in pages.filter { range.contains($0.key) }.map(\.value) }
            source.file = new.id
            source.name = new.name
            source.page = part?.min() ?? 0
            tasks[index].lastPage = part?.max()
            tasks[index].source = source
        }
    }

    func tasks(in folder: Subject.ID) -> [PlanTask] { tasks.filter { $0.subject == folder } }

    func tasks(with file: SubjectFile, in folder: Subject) -> [PlanTask] {
        tasks.filter { $0.source?.subject == folder.id && $0.source?.file == file.id }
    }

    mutating func remove(_ gone: [PlanTask]) {
        let ids = Set(gone.map(\.id))
        tasks.removeAll { ids.contains($0.id) }
    }
}

// MARK: - Over several days

extension PlanTask {
    /// Minutes for one page, for a first guess.
    static let minutesPerPage = 1.25

    static func minutes(forPages count: Int) -> Int {
        max(5, Int((Double(count) * minutesPerPage / 5).rounded()) * 5)
    }

    /// The same for so many pages a day, each part on the next day that has
    /// room: not on a free day, and not on one for a little only.
    ///
    /// The minutes of the whole go to the parts by their pages.
    func spread(pagesPerDay: Int, days: StudyDays) -> [PlanTask] {
        guard let pages, pagesPerDay > 0, pages.count > pagesPerDay, let source else { return [self] }
        var result: [PlanTask] = [], day = day
        for first in stride(from: pages.lowerBound, through: pages.upperBound, by: pagesPerDay) {
            // The first day was chosen, so it is right.
            if !result.isEmpty { day = days.next(after: day) }
            var part = self
            let last = min(first + pagesPerDay - 1, pages.upperBound)
            if !result.isEmpty { part = PlanTask(kind: kind, words: words, subject: subject, day: day, minutes: 0) }
            part.source = source
            part.source?.page = first
            part.source?.sheet = first == source.page ? source.sheet : nil
            part.lastPage = last
            part.minutes = max(1, Int((Double(minutes) * Double(last - first + 1) / Double(pages.count)).rounded()))
            result.append(part)
        }
        return result
    }
}

extension StudyDays {
    /// The next day with time for more than a little. The next one at all when
    /// there is none for two months.
    func next(after day: StudyDay) -> StudyDay {
        (1...60).lazy.map { day.adding($0) }.first { !free.contains($0) && load(on: $0) != .little } ?? day.adding(1)
    }
}
