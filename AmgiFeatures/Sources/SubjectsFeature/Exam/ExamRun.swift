//
//  ExamRun.swift
//  SubjectsFeature
//

import Foundation
import Observation
import PencilKit
import Theme

/// An exam while someone writes it, and later while they look at the answers.
@Observable @MainActor
final class ExamRun: Identifiable {
    let place: ExamPlace
    let subject: Subject
    /// `nil` for an exam from cards.
    let sheet: SubjectFile?
    private(set) var exam: ExamTry
    private(set) var clock: ExamClock
    /// The time was over, and they went on.
    private(set) var goesOn: Bool
    /// The question on screen.
    var open = 0
    var error: String?

    @ObservationIgnored private var ink: [UUID: PKDrawing] = [:]
    @ObservationIgnored private var unsaved: Set<UUID> = []
    /// For an exam from cards: the questions with something on their paper.
    private(set) var answered: Set<UUID> = []

    init(_ kept: KeptTry, in subject: Subject) {
        place = kept.place
        sheet = kept.sheet
        exam = kept.exam
        self.subject = subject
        let clock = ExamClock(limit: kept.exam.minutes.map { Double($0) * 60 }, used: kept.exam.seconds)
        self.clock = clock
        goesOn = clock.left().map { $0 <= 0 } ?? false
        guard kept.sheet == nil else { return }
        for question in exam.questions where !drawing(for: question.id).strokes.isEmpty { answered.insert(question.id) }
    }

    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }

    var isHandedIn: Bool { exam.handedIn != nil }
    var question: ExamTry.Question? { exam.questions.indices.contains(open) ? exam.questions[open] : nil }

    // MARK: Time

    func goOn(now: Date = .now) {
        guard !isHandedIn else { return }
        clock.start(at: now)
    }

    func pause(now: Date = .now) {
        clock.pause(at: now)
        save(now: now)
    }

    func writeOnAfterTime() { goesOn = true }

    /// - Parameter isStopped: nobody handed it in; what is written stays.
    func handIn(isStopped: Bool = false, now: Date = .now) {
        clock.pause(at: now)
        exam.handedIn = now
        exam.isStopped = isStopped
        open = 0
        save(now: now)
    }

    /// Also between two breaks: an app can be closed at any time.
    func save(now: Date = .now) {
        exam.seconds = clock.used(at: now)
        do {
            for id in unsaved {
                let drawing = drawing(for: id)
                try place.folder.save(drawing.strokes.isEmpty ? nil : drawing.dataRepresentation(), for: .sheet(id))
                unsaved.remove(id)
            }
            try place.save(exam)
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Paper

    func drawing(for question: UUID) -> PKDrawing {
        if let known = ink[question] { return known }
        let drawing = place.folder.ink(.sheet(question)).flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
        ink[question] = drawing
        return drawing
    }

    func write(_ drawing: PKDrawing, for question: UUID) {
        ink[question] = drawing
        unsaved.insert(question)
        let isEmpty = drawing.strokes.isEmpty
        if answered.contains(question) == isEmpty {
            if isEmpty { answered.remove(question) } else { answered.insert(question) }
        }
    }

    // MARK: Questions

    func go(to index: Int) { open = min(max(index, 0), max(exam.questions.count - 1, 0)) }

    func toggleMark(_ id: UUID) { change(id) { $0.isMarked.toggle() } }

    /// Never more than the question is worth, and never less than nothing.
    func give(_ points: Double, to id: UUID) { change(id) { $0.got = min(max(points, 0), $0.points) } }

    /// What the app read from the sheet can be wrong.
    func setPoints(_ points: Double, of id: UUID) {
        change(id) {
            $0.points = max(points, 0)
            $0.got = $0.got.map { min($0, max(points, 0)) }
        }
    }

    func rename(_ id: UUID, to title: String) { change(id) { $0.title = title } }

    func addQuestion() {
        exam.questions.append(.init(title: L("Question \(exam.questions.count + 1)"), page: exam.questions.last?.page ?? 0, points: 5))
        save()
    }

    func remove(_ ids: Set<UUID>) {
        exam.questions.removeAll { ids.contains($0.id) }
        go(to: open)
        save()
    }

    func setSolution(_ file: SubjectFile?) {
        exam.solution = file?.id
        save()
    }

    private func change(_ id: UUID, _ edit: (inout ExamTry.Question) -> Void) {
        guard let index = exam.questions.firstIndex(where: { $0.id == id }) else { return }
        // A copy, so `edit` may read the exam.
        var new = exam.questions[index]
        edit(&new)
        exam.questions[index] = new
        save()
    }
}
