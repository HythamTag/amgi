//
//  CardExamSetup.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// A new exam with questions from the cards of a folder.
struct CardExamSetup: View {
    let deck: DeckTreeNode
    let subject: Subject
    let files: SubjectFiles
    /// Called when this sheet can close, with an exam that is ready.
    let onStart: (ExamRun) -> Void

    @State private var wishes = ExamCards.Wishes()
    @State private var pools: [ExamMaker.Pool]?
    @State private var isMaking = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var used: [ExamMaker.Pool] { (pools ?? []).filter { wishes.topics?.contains($0.topic) ?? true } }
    private var available: Int { used.reduce(0) { $0 + $1.count } }
    private var seen: Int { used.reduce(0) { $0 + $1.seen.count } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    choice(L("Time"), $wishes.minutes, [30, 60, 90]) { L("\($0) min") }
                    choice(L("Questions"), $wishes.count, [8, 12, 20]) { $0.formatted() }
                    if let pools, pools.count > 1 {
                        NavigationLink { TopicList(pools: pools, chosen: $wishes.topics) } label: {
                            LabeledContent(L("From")) { Text(from(pools)) }
                        }
                        .accessibilityIdentifier("exam.topics")
                    }
                    Toggle(L("More of What I Often Miss"), isOn: $wishes.prefersWeak)
                } footer: {
                    if pools != nil { Text(note) }
                }
                .groupedRows()
                Section {
                    promise("lock", L("No help"), L("Slides and answers stay hidden"))
                    promise("number", L("Every question has points"), L("\(wishes.minutes) points in all"))
                    promise("arrow.counterclockwise", L("At the end"), L("Only what you missed comes back"))
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Practice Exam"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Start")) { Task { await start() } }
                        .disabled(available == 0 || isMaking)
                        .accessibilityIdentifier("exam.start")
                }
            }
        }
        .task {
            do {
                pools = try await ExamCards().pools(ExamCards.topics(of: deck))
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
        }
        .subjectError($error)
    }

    private func choice(_ title: String, _ value: Binding<Int>, _ options: [Int], name: @escaping (Int) -> String) -> some View {
        LabeledContent(title) {
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { Text(name($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 280)
        }
    }

    private func promise(_ symbol: String, _ title: String, _ detail: String) -> some View {
        LabeledContent { Text(detail) } label: { Label(title, systemImage: symbol) }
    }

    private func from(_ pools: [ExamMaker.Pool]) -> String {
        guard let chosen = wishes.topics else { return L("Everything") }
        return chosen.count == 1 ? chosen.first ?? "" : L("\(chosen.count) of \(pools.count) parts")
    }

    private var note: String {
        if available == 0 { return L("There are no cards to ask about.") }
        if available < wishes.count { return L("Only \(L("\(available) cards")) to ask about, so the exam is shorter.") }
        if seen < wishes.count { return L("You have not studied enough of these cards yet, so some questions will be new.") }
        return L("The questions come from \(L("\(seen) cards")) that you have studied.")
    }

    private func start() async {
        guard let pools else { return }
        isMaking = true
        defer { isMaking = false }
        do {
            let exam = try await ExamCards().exam(wishes, from: pools)
            guard !exam.questions.isEmpty else { return }
            let kept = KeptTry(place: files.newPlace(for: exam, on: nil, in: subject), exam: exam)
            try kept.place.save(exam)
            onStart(ExamRun(kept, in: subject))
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct TopicList: View {
    let pools: [ExamMaker.Pool]
    /// `nil` means all of them.
    @Binding var chosen: Set<String>?

    @Environment(\.palette) private var palette

    var body: some View {
        List {
            Section {
                row(L("Everything"), count: nil, isOn: chosen == nil) { chosen = nil }
            }
            .groupedRows()
            Section {
                ForEach(pools, id: \.topic) { pool in
                    row(pool.topic, count: pool.count, isOn: chosen?.contains(pool.topic) ?? false) { toggle(pool.topic) }
                }
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(L("From"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ topic: String) {
        var new = chosen ?? []
        if new.remove(topic) == nil { new.insert(topic) }
        chosen = new.isEmpty || new.count == pools.count ? nil : new
    }

    private func row(_ title: String, count: Int?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(palette.textPrimary)
                Spacer(minLength: AmgiSpacing.md)
                if let count { Text(count, format: .number).monospacedDigit().foregroundStyle(palette.textSecondary) }
                Image(systemName: "checkmark")
                    .foregroundStyle(palette.accent)
                    .opacity(isOn ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
