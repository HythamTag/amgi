//
//  ExamSheets.swift
//  SubjectsFeature
//

import Foundation

/// Which documents of a folder are exams or worksheets, and which ones belong
/// to them: the solution, and the empty paper for the answers. Only names
/// count: a folder can have hundreds of files.
struct ExamSheets: Sendable {
    /// To solve, in the order of the folder.
    let sheets: [SubjectFile]
    private let solutions: [Partner]
    private let papers: [Partner]
    private let names: [SubjectFile.ID: Name]

    private struct Partner: Sendable {
        let file: SubjectFile
        let name: Name
    }

    init(_ documents: [SubjectFile]) {
        let all = documents.map { Partner(file: $0, name: Name($0)) }
        names = Dictionary(all.map { ($0.file.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        solutions = all.filter { $0.name.role == .solution }
        papers = all.filter { $0.name.role == .paper }
        let open = all.filter { $0.name.role == .sheet }
        // A sheet that is only there together with its solution can be solved
        // too; better than not at all.
        let known = Set(open.map(\.name.plain))
        let alone = solutions.filter { $0.name.isExam && !known.contains($0.name.plain) }
        let shown = Set((open + alone).map(\.file.id))
        sheets = documents.filter { shown.contains($0.id) }
    }

    /// Whether there is anything to solve, or something that belongs to it.
    var hasSheets: Bool { names.values.contains { $0.role != .other } }

    /// Whether the answers can be seen on it.
    func showsAnswers(_ file: SubjectFile) -> Bool { names[file.id]?.role == .solution }

    /// Something to solve, or what belongs to it. All others are to read.
    func isPractice(_ file: SubjectFile) -> Bool { names[file.id].map { $0.role != .other } ?? false }

    func solution(for file: SubjectFile) -> SubjectFile? { partner(of: file, in: solutions) }

    /// The empty sheet for the answers, where an exam has one of its own.
    func paper(for file: SubjectFile) -> SubjectFile? { partner(of: file, in: papers) }

    /// The one with the same name, in the same folder before others. Without
    /// "exam" and "sample" in it only when they lie together.
    private func partner(of file: SubjectFile, in all: [Partner]) -> SubjectFile? {
        guard let name = names[file.id] else { return nil }
        let others = all.filter { $0.file.id != file.id }
        if !name.whole.isEmpty {
            let same = others.filter { $0.name.whole == name.whole }
            if let found = same.first(where: { $0.file.folder == file.folder }) ?? same.first { return found.file }
        }
        guard !name.plain.isEmpty else { return nil }
        return others.first { $0.file.folder == file.folder && $0.name.plain == name.plain }?.file
    }
}

/// What the name of a document says about it.
private struct Name: Sendable {
    enum Role: Sendable { case sheet, solution, paper, other }

    let role: Role
    let isExam: Bool
    /// The name without "solution", and also without words like "exam".
    let whole: [String]
    let plain: [String]

    init(_ file: SubjectFile) {
        let words = Self.words(file.name), all = Set(words), folder = Set(Self.words(file.folder))
        let isOfSheets = !folder.isDisjoint(with: Self.sheetWords.union(Self.questionWords))
        isExam = all.isDisjoint(with: Self.aboutExams) && (!all.isDisjoint(with: Self.sheetWords) || isOfSheets)
        // "Answer Sheet" is paper, "Answers" are a solution.
        let isPaper = zip(words, words.dropFirst()).contains { ["answer", "antwort", "lösungs"].contains($0) && ["sheet", "sheets", "blatt"].contains($1) }
        if isPaper || all.contains("antwortblatt") || all.contains("antwortbogen") {
            role = .paper
        } else if !all.isDisjoint(with: Self.solutionWords) {
            role = .solution
        } else if Self.isOfSolutions(file.folder) {
            role = .solution
        } else {
            role = isExam ? .sheet : .other
        }
        whole = words.filter { !Self.solutionWords.contains($0) && !Self.fillWords.contains($0) }
        plain = whole.filter { !Self.neutralWords.contains($0) }
    }

    /// Questions and solutions in folders of their own have the same names.
    /// "Exams with Solutions" says nothing about one of them.
    private static func isOfSolutions(_ folder: String) -> Bool {
        let words = Set(words(folder.split(separator: "/").last.map(String.init) ?? ""))
        return !words.isDisjoint(with: solutionWords) && words.isDisjoint(with: questionWords.union(["with", "and", "mit", "und"]))
    }

    private static let sheetWords: Set<String> = [
        "exam", "exams", "klausur", "klausuren", "probeklausur", "altklausur", "nachklausur", "midterm", "midterms", "final", "finals",
        "quiz", "quizzes", "test", "mock", "exercise", "exercises", "worksheet", "worksheets", "sheet", "blatt", "assignment", "assignments",
        "homework", "homeworks", "hw", "übung", "übungen", "uebung", "uebungen", "übungsblatt", "uebungsblatt", "aufgaben", "aufgabenblatt",
        "pset", "problems", "tutorial", "tutorium", "rec",
    ]
    private static let solutionWords: Set<String> = [
        "solution", "solutions", "sol", "sols", "soln", "solns", "solved", "answer", "answers", "ans", "lösung", "lösungen", "loesung",
        "loesungen", "musterlösung", "musterloesung", "corrected", "withanswer", "withanswers",
    ]
    /// Only for a folder. In a name they can mean anything.
    private static let questionWords: Set<String> = ["question", "questions", "fragen"]
    /// Say nothing about which exam it is.
    private static let fillWords: Set<String> = [
        "with", "and", "the", "mit", "und", "blank", "question", "questions", "public", "only", "empty", "leer",
    ]
    private static let neutralWords: Set<String> = ["exam", "exams", "klausur", "test", "sample", "sheet", "sheets", "blatt", "paper"]
    /// To learn from, and not to solve.
    private static let aboutExams: Set<String> = [
        "cheat", "cheatsheet", "study", "notes", "slides", "manual", "guide", "companion", "summary", "zusammenfassung", "formulas", "formula", "tricks", "strategy", "resources", "overview",
    ]

    /// "Exam_WS24", "exam-ws24" and "ExamWS24" have the same words.
    private static func words(_ name: String) -> [String] {
        var words: [String] = [], word = "", last: Character?
        func isCut(_ new: Character) -> Bool {
            guard let last else { return false }
            return (last.isLowercase && new.isUppercase) || (last.isLetter && new.isNumber) || (last.isNumber && new.isLetter)
        }
        for letter in name {
            let isWord = letter.isLetter || letter.isNumber
            if !isWord || isCut(letter) {
                if !word.isEmpty { words.append(word) }
                word = ""
            }
            if isWord { word.append(contentsOf: letter.lowercased()) }
            last = isWord ? letter : nil
        }
        return word.isEmpty ? words : words + [word]
    }
}
