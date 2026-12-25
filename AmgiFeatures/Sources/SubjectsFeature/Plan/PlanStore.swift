//
//  PlanStore.swift
//  SubjectsFeature
//

import AppCore
package import DecksFeature
import Foundation
package import Observation
import Theme

/// The plan on disk, and what is done with it. It lies beside the folders, so
/// it is in every backup of them.
@Observable @MainActor
package final class PlanStore {
    private static let file = "plan.json"

    private(set) var plan = StudyPlan()
    /// What just happened, with a way back.
    private(set) var note: String?
    var error: String?

    @ObservationIgnored private var before: StudyPlan?
    @ObservationIgnored private let url: URL
    /// A file that can't be read is never written over.
    @ObservationIgnored private var isDamaged = false

    init(root: URL) { url = root.appending(path: Self.file) }

    package var days: StudyDays { plan.days }

    /// Also after the Files app may have brought another one.
    func load() {
        guard let data = try? Data(contentsOf: url) else {
            isDamaged = FileManager.default.fileExists(atPath: url.path)
            return
        }
        do {
            let read = try JSONDecoder().decode(StudyPlan.self, from: data)
            if read != plan { plan = read }
            isDamaged = false
        } catch {
            isDamaged = true
            showDamage()
        }
    }

    private func showDamage() {
        error = L("Your plan can't be read. The file “\(Self.file)” stays as it is.")
    }

    /// - Parameter note: says what happened, when it is not to be seen.
    func change(note: String? = nil, _ edit: (inout StudyPlan) -> Void) {
        var new = plan
        edit(&new)
        guard new != plan else { return }
        guard !isDamaged else { return showDamage() }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(new).write(to: url, options: .atomic)
            before = note == nil ? nil : plan
            self.note = note
            plan = new
        } catch {
            self.error = error.localizedDescription
        }
    }

    func undo() {
        guard let before else { return }
        change { $0 = before }
        note = nil
    }

    func hideNote() { note = nil }

    // MARK: Things to do

    func toggle(_ task: PlanTask, today: StudyDay = .today()) {
        change { plan in
            var task = task
            task.done = task.done == nil ? today : nil
            plan.set(task)
        }
    }

    func move(_ tasks: [PlanTask], to day: StudyDay) {
        change(note: L("Moved to \(day.name())")) { $0.move(Set(tasks.map(\.id)), to: day) }
    }

    func leaveOut(_ tasks: [PlanTask]) {
        let ids = Set(tasks.map(\.id))
        change(note: L("Left out")) { plan in plan.tasks.removeAll { ids.contains($0.id) } }
    }

    // MARK: Free days

    func setFree(_ isFree: Bool, _ day: StudyDay) {
        change { plan in
            if isFree { plan.days.free.insert(day) } else { plan.days.free.remove(day) }
        }
    }
}

extension StudyDay {
    /// "Today", "Tomorrow", or the day of the week, and the date when it is
    /// further away.
    func name(from today: StudyDay = .today()) -> String {
        switch today.days(to: self) {
        case 0: L("Today")
        case 1: L("Tomorrow")
        case -6 ... -1, 2...6: date().formatted(.dateTime.weekday(.wide))
        default: date().formatted(.dateTime.weekday(.abbreviated).day().month(.wide))
        }
    }
}

enum PlanTime {
    /// "45 min", "1 h 5 min".
    static func text(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return L("\(rest) min") }
        return rest == 0 ? L("\(hours) h") : L("\(hours) h \(rest) min")
    }
}
