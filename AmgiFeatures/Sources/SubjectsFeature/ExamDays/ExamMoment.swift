//
//  ExamMoment.swift
//  SubjectsFeature
//

import AppCore
import Foundation

/// The days around an exam ask for something else than the others.
enum ExamMoment: Equatable, Identifiable {
    /// Today or tomorrow, and not over yet.
    case near(Subject, Date, isToday: Bool)
    /// Just over; nobody has said yet what happens with the folder.
    case over(Subject, Date)

    var id: String {
        switch self {
        case .near(let subject, _, _): "near " + subject.id
        case .over(let subject, _): "over " + subject.id
        }
    }

    /// After that the question would come out of nowhere.
    private static let asks = 30

    /// The exams to come first, then those that are over.
    static func all(
        _ folders: [(subject: Subject, settings: SubjectSettings)], now: Date = .now, calendar: Calendar = .current
    ) -> [ExamMoment] {
        let exams = folders.compactMap { folder in
            folder.settings.putAway == nil ? folder.settings.examDate.map { (folder.subject, folder.settings, $0) } : nil
        }
        .sorted { $0.2 < $1.2 }
        let near = exams.compactMap { subject, _, exam -> ExamMoment? in
            let days = calendar.days(from: now, to: exam)
            return exam > now && days <= 1 ? .near(subject, exam, isToday: days == 0) : nil
        }
        let over = exams.compactMap { subject, settings, exam -> ExamMoment? in
            guard exam <= now, calendar.days(from: exam, to: now) <= asks, settings.lastExam != exam else { return nil }
            return .over(subject, exam)
        }
        return near + over
    }
}
