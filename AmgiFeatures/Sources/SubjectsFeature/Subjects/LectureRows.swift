//
//  LectureRows.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppCore
import DecksFeature
import Dependencies
import SwiftUI
import Theme
import UI

/// The lectures a folder still waits for, below those that are here.
struct LectureRows: View {
    let store: FolderStore
    let subject: Subject
    let documents: [SubjectFile]
    /// The cards learn until the exam, so there is a plan to keep room in.
    let hasPlan: Bool
    let onSet: () -> Void
    /// One of the new files is a lecture.
    let onArrived: (SubjectFile) -> Void

    @Environment(\.palette) private var palette

    /// More rows would only repeat themselves.
    private static let most = 3

    private var settings: SubjectSettings { store.settings(of: subject) }
    private var exam: Date? { settings.examDate.flatMap { $0 > .now ? $0 : nil } }

    var body: some View {
        if let exam {
            if let lectures = settings.lectures, lectures.left > 0 {
                let new = documents.filter { !lectures.known.contains($0.id) }
                Section {
                    ForEach(new.prefix(Self.most)) { newFile($0) }
                    if new.count > 1 {
                        Button(L("None of the \(new.count) new files is a lecture")) { store.know(new, in: subject) }
                    }
                    let days = lectures.days(until: StudyDay.today().days(to: StudyDay(exam)))
                    ForEach(days.prefix(Self.most).enumerated().map(\.offset), id: \.self) { index in
                        coming(lectures.weeks == nil ? nil : StudyDay.today().adding(days[index]), isNext: index == 0, cards: lectures.cards)
                    }
                    if days.count > Self.most {
                        Button(L("And \(days.count - Self.most) more"), action: onSet)
                    }
                } header: {
                    Text("Still to Come", bundle: .module)
                }
                .groupedRows()
            } else if settings.lectures == nil, !documents.isEmpty {
                question
            }
        }
    }

    private func coming(_ day: StudyDay?, isNext: Bool, cards: Int) -> some View {
        Button(action: onSet) {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: "calendar.badge.clock")
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title(day, isNext: isNext)).foregroundStyle(palette.textPrimary)
                    if hasPlan, cards > 0 {
                        Text("room for \(cards) cards", bundle: .module)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("lectures.coming")
    }

    private func title(_ day: StudyDay?, isNext: Bool) -> String {
        guard let day else { return isNext ? L("Next lecture") : L("Lecture") }
        let date = day.date().formatted(.dateTime.day().month(.wide))
        return isNext ? L("Next lecture, about \(date)") : L("Lecture, about \(date)")
    }

    private func newFile(_ file: SubjectFile) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("“\(file.name)” is new. Is it the next lecture?", bundle: .module)
                .foregroundStyle(palette.textPrimary)
            HStack(spacing: AmgiSpacing.sm) {
                Button(L("Yes, It Is")) { onArrived(file) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("lectures.yes")
                Button(L("No")) { store.know([file], in: subject) }
                    .buttonStyle(.bordered)
            }
            .buttonBorderShape(.capsule)
        }
        .padding(.vertical, AmgiSpacing.xs)
    }

    /// Only once: "No" is an answer too.
    private var question: some View {
        Section {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Text("Will more lectures come?", bundle: .module)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                Text("Say about how many. Your plan keeps room for them, also when you don't know the topics yet.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                HStack(spacing: AmgiSpacing.sm) {
                    Button(L("Yes…"), action: onSet)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("lectures.set")
                    Button(L("No, All Are Here")) { store.setLectures(ComingLectures(), of: subject) }
                        .buttonStyle(.bordered)
                }
                .buttonBorderShape(.capsule)
            }
            .padding(.vertical, AmgiSpacing.xs)
        }
        .groupedRows()
    }
}

/// A new lecture is here: how to learn it.
struct LectureArrivedSheet: View {
    private enum Way: CaseIterable, Hashable {
        case making, file, reading
    }

    let store: FolderStore
    let subject: Subject
    let file: SubjectFile
    let deck: DeckInfo?
    let onOpen: () -> Void
    let onImport: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Dependency(\.cardClient) private var cardClient
    @State private var way = Way.making
    /// The cards that are there now; `nil` until they are counted.
    @State private var total: Int?
    /// The plan now, and with this lecture.
    @State private var now: ExamOutlook?
    @State private var after: [Way: ExamOutlook] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        ForEach(Way.allCases, id: \.self) { row($0) }
                    } header: {
                        Text("How do you want to learn it?", bundle: .module)
                    } footer: {
                        if let effect { Text(effect) }
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("“\(file.name)” Is Here"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Later")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(way == .file ? L("Choose File…") : L("Open"), action: start)
                        .disabled(total == nil)
                        .accessibilityIdentifier("lectures.start")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            guard let deck else { return total = 0 }
            let cards = (try? await cardClient.search(DeckSearch.term(deck.name)).count) ?? 0
            total = cards
            let forecasts = DeckForecasts(), free = store.plan.days.freeOffsets(), lectures = store.settings(of: subject).lectures
            now = try? await forecasts.outlook(of: deck, free: free, lectures: lectures)
            guard now != nil else { return }
            for choice in Way.allCases {
                after[choice] = try? await forecasts.outlook(of: deck, free: free, lectures: with(choice, total: cards))
            }
        }
    }

    private func with(_ way: Way, total: Int) -> ComingLectures? {
        var lectures = store.settings(of: subject).lectures
        lectures?.arrive(file.id, getsCards: way != .reading, total: total)
        return lectures
    }

    private var effect: String? {
        guard let now, let after = after[way] else { return nil }
        let new = L("\(after.newPerDay) new cards a day")
        if after.isLate { return L("\(new) from now on, up to the exam. There is no quiet time left.") }
        if after.newPerDay == now.newPerDay {
            return way == .reading ? L("Your plan stays as it is.") : L("Your plan has room for its cards already. Nothing changes.")
        }
        return L("\(new) from now on. Today it is \(now.newPerDay).")
    }

    private func row(_ choice: Way) -> some View {
        let (title, detail, symbol) = switch choice {
        case .making: (L("Make cards while I read"), L("Draw a loop around a formula and tap “Card…”"), "lasso")
        case .file: (L("Get cards from a file"), L("An Anki deck or a table"), "square.and.arrow.down")
        case .reading: (L("Only read it"), L("No cards for this lecture"), "book")
        }
        return Button { way = choice } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: symbol)
                    .foregroundStyle(palette.accent)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title).foregroundStyle(palette.textPrimary)
                    Text(detail)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .foregroundStyle(palette.accent)
                    .opacity(way == choice ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(way == choice ? .isSelected : [])
    }

    private func start() {
        guard let total, let lectures = with(way, total: total) else { return }
        store.setLectures(lectures, of: subject)
        dismiss()
        if way == .file { onImport() } else { onOpen() }
    }
}

/// How the cards of a folder get to the exam, in one line.
struct OutlookRow: View {
    let outlook: ExamOutlook
    /// How many are still to come.
    let lectures: Int

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Label(OutlookText.text(outlook, lectures: lectures), systemImage: outlook.isLate ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(outlook.isLate ? palette.warning : palette.positive)
            Spacer(minLength: 0)
            Text("Timing", bundle: .module).foregroundStyle(palette.accent)
        }
        .contentShape(.rect)
    }

}

/// How far the goal of a folder's deck is.
struct GoalRow: View {
    let goal: GoalOutlook

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Label(OutlookText.text(goal), systemImage: goal.isLate ? "exclamationmark.triangle.fill" : goal.isReached ? "checkmark.circle.fill" : "flag.checkered")
                .foregroundStyle(goal.isLate ? palette.warning : goal.isReached ? palette.positive : palette.textPrimary)
            Spacer(minLength: 0)
            Text("Timing", bundle: .module).foregroundStyle(palette.accent)
        }
        .contentShape(.rect)
    }
}

/// The way to an exam or a goal in one sentence.
enum OutlookText {
    static func text(_ goal: GoalOutlook) -> String {
        if goal.isReached { return goal.done == 0 ? L("No new cards wait for your goal") : L("Goal reached: \(goal.done) cards. Set the next one") }
        let day = goal.day.formatted(.dateTime.day().month(.wide))
        return L("Goal: \(goal.done) of \(goal.cards) cards by \(day), \(goal.newPerDay) new a day")
    }

    /// For the little room on a folder. `nil` when there is nothing to do for it.
    static func short(_ goal: GoalOutlook) -> String? {
        if goal.isReached { return goal.done == 0 ? nil : L("Goal reached") }
        return L("\(goal.done) of \(goal.cards) by \(goal.day.formatted(.dateTime.day().month(.abbreviated)))")
    }

    /// - Parameter lectures: how many are still to come.
    static func text(_ outlook: ExamOutlook, lectures: Int) -> String {
        if outlook.mostPerDay == 0 { return L("You have seen all cards. Only repeats are left.") }
        let new = L("\(outlook.newPerDay) new cards a day")
        if outlook.isLate { return L("\(new), up to the exam. There is no quiet time left.") }
        let day = StudyDay.today().adding(outlook.lastNewDay).date().formatted(.dateTime.day().month(.wide))
        return lectures == 0 ? L("\(new), all seen by \(day)") : L("\(new), all seen by \(day), with room for \(L("\(lectures) more lectures"))")
    }
}
