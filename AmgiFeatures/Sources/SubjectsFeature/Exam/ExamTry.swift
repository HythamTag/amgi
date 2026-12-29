//
//  ExamTry.swift
//  SubjectsFeature
//

import Foundation

/// One time that someone wrote an exam: on a sheet of the folder, or with
/// questions from their own cards.
struct ExamTry: Codable, Equatable, Identifiable, Sendable {
    struct Question: Codable, Equatable, Identifiable, Sendable {
        /// Also the name of its paper, when it is a card.
        let id: UUID
        var title: String
        /// Of the sheet, counted from zero.
        var page: Int
        var points: Double
        /// `nil` until someone looked at the answer.
        var got: Double?
        var isMarked: Bool
        /// The card it comes from, as its `NoteID`, and its deck.
        var note: Int64?
        var topic: String?

        init(
            id: UUID = UUID(), title: String, page: Int = 0, points: Double, got: Double? = nil, isMarked: Bool = false,
            note: Int64? = nil, topic: String? = nil
        ) {
            self.id = id
            self.title = title
            self.page = page
            self.points = points
            self.got = got
            self.isMarked = isMarked
            self.note = note
            self.topic = topic
        }

        /// So few points that it should come again.
        var isMissed: Bool { got.map { $0 < points * 0.6 } ?? false }

        /// What it is about: the deck of a card, or what stands behind
        /// “Exercise 3:” on a sheet. `nil` when that has only a number, or a
        /// whole question there.
        var about: String? {
            if let topic { return topic }
            guard note == nil, let colon = title.firstIndex(of: ":") else { return nil }
            let name = title[title.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            return name.isEmpty || name.hasSuffix("?") || name.split(separator: " ").count > 6 ? nil : name
        }
    }

    let id: UUID
    let started: Date
    /// `nil` without a limit.
    var minutes: Int?
    /// How long it was written on, without the breaks.
    var seconds: Double
    var handedIn: Date?
    /// Nobody handed it in; it was only stopped.
    var isStopped: Bool
    var questions: [Question]
    /// The document with the solution, as `SubjectFile.id`.
    var solution: String?
    /// The answers are written on a sheet of their own, as `SubjectFile.id`.
    var answers: String?
    /// Only one exercise of the sheet, by its title. It says nothing about the
    /// whole sheet.
    var part: String?

    init(
        id: UUID = UUID(), started: Date = .now, minutes: Int?, seconds: Double = 0, handedIn: Date? = nil, isStopped: Bool = false,
        questions: [Question], solution: String? = nil, answers: String? = nil, part: String? = nil
    ) {
        self.id = id
        self.started = started
        self.minutes = minutes
        self.seconds = seconds
        self.handedIn = handedIn
        self.isStopped = isStopped
        self.questions = questions
        self.solution = solution
        self.answers = answers
        self.part = part
    }

    var points: Double { questions.reduce(0) { $0 + $1.points } }
    var got: Double { questions.reduce(0) { $0 + ($1.got ?? 0) } }
    var isChecked: Bool { handedIn != nil && !questions.isEmpty && questions.allSatisfy { $0.got != nil } }
    /// Of 100. `nil` as long as not all answers were looked at.
    var percent: Int? { isChecked && points > 0 ? Int((got / points * 100).rounded()) : nil }
    var missed: [Question] { questions.filter(\.isMissed) }

    /// The cards that were missed the last time they were asked.
    static func missedNotes(_ tries: [ExamTry]) -> [Int64] {
        var last: [Int64: Bool] = [:], order: [Int64] = []
        for question in tries.sorted(by: { $0.started > $1.started }).flatMap(\.questions) {
            guard let note = question.note, question.got != nil, last[note] == nil else { continue }
            last[note] = question.isMissed
            order.append(note)
        }
        return order.filter { last[$0] == true }
    }

    // MARK: Topics

    struct Topic: Equatable, Identifiable, Sendable {
        let name: String
        var got: Double
        var points: Double

        var id: String { name }
        var share: Double { points > 0 ? got / points : 0 }
    }

    /// The weakest first. Only what was looked at counts, and of each question
    /// only the last time: who learned it is not weak any more.
    static func topics(_ tries: [ExamTry]) -> [Topic] {
        var asked: [Question] = [], known: Set<String> = []
        for exam in tries.sorted(by: { $0.started > $1.started }) {
            for question in exam.questions where question.got != nil && question.about != nil {
                let name = question.note.map { "\($0)" } ?? "\(exam.solution ?? "") \(question.title)"
                if known.insert(name).inserted { asked.append(question) }
            }
        }
        return Dictionary(grouping: asked) { topicWords($0.about ?? "") }.values.map { all in
            Topic(name: commonName(all.compactMap(\.about)), got: all.reduce(0) { $0 + ($1.got ?? 0) }, points: all.reduce(0) { $0 + $1.points })
        }
        .sorted { ($0.share, $0.name) < ($1.share, $1.name) }
    }

    /// The same for “Tactile and Visual Sensing” and “Visual and Tactile
    /// Sensing”: old exams name their exercises in both ways.
    static func topicWords(_ name: String) -> Set<String> {
        let words = Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let small: Set = ["and", "of", "the", "in", "for", "und", "der", "die", "das", "von", "für"]
        return words.isSubset(of: small) ? words : words.subtracting(small)
    }

    /// The one that most of them have.
    static func commonName(_ names: [String]) -> String {
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.min { ($1.value, $0.key) < ($0.value, $1.key) }?.key ?? ""
    }
}

// MARK: - On disk

/// Where a try lies, together with what was written.
struct ExamPlace: Hashable, Sendable {
    static let sheetTries = "Tries"
    static let cardExams = "Practice Exams"
    private static let file = "try.json"

    let folder: WritingFolder
    /// What is written on the answer sheet.
    var answers: WritingFolder { WritingFolder(url: folder.url.appending(path: "Answer Sheet", directoryHint: .isDirectory)) }

    func load() -> ExamTry? {
        guard let data = try? Data(contentsOf: folder.url.appending(path: Self.file)) else { return nil }
        return try? JSONDecoder().decode(ExamTry.self, from: data)
    }

    func save(_ exam: ExamTry) throws {
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try JSONEncoder().encode(exam).write(to: folder.url.appending(path: Self.file), options: .atomic)
    }

    static func == (a: ExamPlace, b: ExamPlace) -> Bool { a.folder.url.path == b.folder.url.path }
    func hash(into hasher: inout Hasher) { hasher.combine(folder.url.path) }
}

/// A try and where it lies.
struct KeptTry: Identifiable, Equatable, Sendable {
    let place: ExamPlace
    var exam: ExamTry
    /// `nil` for an exam from cards.
    var sheet: SubjectFile?

    var id: UUID { exam.id }
}

extension SubjectFiles {
    /// They go wherever the document goes: into another folder, into the
    /// trash, and back.
    private func triesFolder(of file: SubjectFile, in subject: Subject) -> URL {
        writing(on: file, of: subject).url.appending(path: ExamPlace.sheetTries, directoryHint: .isDirectory)
    }

    private func cardExamsFolder(of subject: Subject) -> URL {
        subject.url.appending(path: Self.writingFolder, directoryHint: .isDirectory)
            .appending(path: ExamPlace.cardExams, directoryHint: .isDirectory)
    }

    /// Clean paper: what is written on the document itself is not on it.
    func newPlace(for exam: ExamTry, on file: SubjectFile?, in subject: Subject) -> ExamPlace {
        let folder = file.map { triesFolder(of: $0, in: subject) } ?? cardExamsFolder(of: subject)
        return ExamPlace(folder: WritingFolder(url: folder.appending(path: exam.id.uuidString, directoryHint: .isDirectory)))
    }

    /// The newest first.
    func tries(of file: SubjectFile, in subject: Subject) -> [KeptTry] {
        kept(in: triesFolder(of: file, in: subject), sheet: file)
    }

    func cardExams(in subject: Subject) -> [KeptTry] { kept(in: cardExamsFolder(of: subject), sheet: nil) }

    private func kept(in folder: URL, sheet: SubjectFile?) -> [KeptTry] {
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return found.compactMap { url in
            let place = ExamPlace(folder: WritingFolder(url: url))
            return place.load().map { KeptTry(place: place, exam: $0, sheet: sheet) }
        }
        .sorted { $0.exam.started > $1.exam.started }
    }

    func delete(_ kept: KeptTry) throws { try FileManager.default.removeItem(at: kept.place.folder.url) }
}
