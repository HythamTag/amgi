//
//  ComingLecturesView.swift
//  DecksFeature
//

import AnkiClients
package import AnkiKit
import AppCore
import AppShared
import Dependencies
package import Foundation
package import SwiftUI
import Theme
import UI

/// How many lectures are still to come. A guess for each question is there
/// already, so "Done" is always a good answer.
package struct ComingLecturesView: View {
    private let deck: DeckInfo?
    private let exam: Date?
    private let onSave: (ComingLectures) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Dependency(\.collectionStore) private var store
    @Dependency(\.cardClient) private var cardClient
    @State private var lectures: ComingLectures
    @State private var model: TimingModel?
    /// The deck shall learn until the exam, if it does not yet.
    @State private var startsPlan = true
    /// How many cards the lectures had that are here.
    @State private var usual: Int?
    @State private var isSaving = false
    private let isFirst: Bool
    @State private var error: String?

    /// - Parameters:
    ///   - deck: `nil` when there are no cards yet.
    ///   - lectures: `nil` asks for the first time.
    package init(
        deck: DeckInfo?, exam: Date?, lectures: ComingLectures?, days: StudyDays, onSave: @escaping (ComingLectures) -> Void
    ) {
        self.deck = deck
        self.exam = exam
        self.onSave = onSave
        isFirst = lectures == nil
        _lectures = State(initialValue: lectures ?? ComingLectures(left: 1))
        _model = State(initialValue: deck.map { TimingModel(deck: $0, days: days) })
    }

    package var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        NumberRow(title: L("How many are left?"), value: $lectures.left.int32, range: 0...60)
                    } footer: {
                        Text("A guess is enough. When a lecture comes, the app takes the real number.", bundle: .module)
                    }
                    if lectures.left > 0 {
                        rhythm
                        size
                        if let model, model.isLoaded { plan(model) }
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Lectures Still to Come"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { Task { await save() } }
                        .disabled(isSaving)
                        .accessibilityIdentifier("lectures.done")
                }
            }
        }
        .task {
            await model?.load()
            await findUsual()
        }
        .alert(L("Couldn't Save the Times"), isPresented: Binding { error != nil } set: { if !$0 { error = nil } }) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Questions

    private var rhythm: some View {
        Section(L("How often does a new one come?")) {
            Picker(L("How often does a new one come?"), selection: $lectures.weeks) {
                Text("Every week", bundle: .module).tag(Optional(1))
                Text("2 weeks", bundle: .module).tag(Optional(2))
                Text("3 weeks", bundle: .module).tag(Optional(3))
                Text("It changes", bundle: .module).tag(Int?.none)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("lectures.weeks")
            if lectures.weeks != nil {
                DatePicker(L("The next one comes about"), selection: next, in: Date.now..., displayedComponents: .date)
            }
        }
    }

    private var next: Binding<Date> {
        Binding { max(lectures.next.date(), .now) } set: { lectures.next = StudyDay($0) }
    }

    private var size: some View {
        Section {
            NumberRow(title: L("Cards in one lecture, about"), value: $lectures.cards.int32, range: 0...999)
        } footer: {
            if let usual { Text("Your lectures have about \(usual) cards each.", bundle: .module) }
        }
    }

    // MARK: What it means

    @ViewBuilder
    private func plan(_ model: TimingModel) -> some View {
        let isPlanned = model.plan.kind == .exam
        if !isPlanned, let exam {
            Section {
                Toggle(L("Plan my cards until the exam"), isOn: $startsPlan)
                    .accessibilityIdentifier("lectures.plan")
            } footer: {
                Text("The exam is on \(exam.formatted(.dateTime.day().month(.wide))). The app works out the new cards a day, with room for these lectures.", bundle: .module)
            }
        }
        if isPlanned || startsPlan, let now = way(model, waits: false), let later = way(model, waits: true) {
            Section(L("Until they come")) {
                choice(
                    L("Learn a little more now"), L("\(L("\(now.newPerDay) new cards a day")), every day"),
                    isOn: !lectures.waits
                ) { lectures.waits = false }
                choice(
                    L("Wait for them"), L("\(L("\(later.newPerDay) new cards a day")) now, up to \(later.mostPerDay) later"),
                    isOn: lectures.waits
                ) { lectures.waits = true }
            }
            Section { WayResult(way: lectures.waits ? later : now, lectures: lectures.left) }
        }
    }

    private func way(_ model: TimingModel, waits: Bool) -> TimingForecast.Way? {
        var lectures = lectures
        lectures.waits = waits
        return model.way(to: model.plan.kind == .exam ? model.plan.exam : exam, lectures: lectures)
    }

    private func choice(_ title: String, _ detail: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AmgiSpacing.md) {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title).foregroundStyle(palette.textPrimary)
                    Text(detail)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .foregroundStyle(palette.accent)
                    .opacity(isOn ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The parts of the deck are its lectures. Most of them say how large one
    /// is; a very small or large part does not.
    private func findUsual() async {
        guard let deck, let parts = try? await store.tree().find(deck.id)?.children, parts.count > 1 else { return }
        var sizes: [Int] = []
        for part in parts.prefix(40) {
            guard let cards = try? await cardClient.search(DeckSearch.term(part.fullName)) else { return }
            if cards.count >= 10 { sizes.append(cards.count) }
        }
        guard sizes.count > 1, !Task.isCancelled else { return }
        let middle = min(999, max(10, (sizes.sorted()[sizes.count / 2] + 5) / 10 * 10))
        usual = middle
        if isFirst, lectures.cards == ComingLectures.usualCards { lectures.cards = middle }
    }

    // MARK: Saving

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        if lectures.left > 0, startsPlan, let exam, let model, model.isLoaded, model.plan.kind != .exam {
            model.choose(.exam, exam: exam)
            model.lectures = lectures
            // Its parts are lectures of the same exam.
            model.includesSubdecks = !model.subdecks.isEmpty
            guard await model.save() else {
                error = model.error
                return
            }
        }
        onSave(lectures)
        dismiss()
    }
}

/// Whether the plan works, in one sentence.
struct WayResult: View {
    let way: TimingForecast.Way
    /// How many are still to come.
    var lectures = 0

    @Environment(\.palette) private var palette

    var body: some View {
        if way.mostPerDay == 0 {
            Label(L("You have seen all cards. Only repeats are left."), systemImage: "checkmark.circle.fill")
                .foregroundStyle(palette.positive)
        } else if way.isLate {
            Label(L("\(new), up to the exam. There is no quiet time left."), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warning)
        } else {
            Label(lectures == 0 ? seen : L("\(seen) There is room for \(L("\(lectures) more lectures"))."), systemImage: "checkmark.circle.fill")
                .foregroundStyle(palette.positive)
        }
    }

    private var new: String { L("\(way.newPerDay) new cards a day") }

    private var seen: String {
        let day = (Calendar.current.date(byAdding: .day, value: way.lastNewDay, to: .now) ?? .now).formatted(.dateTime.day().month(.wide))
        return way.newPerDay == 0
            ? L("No new cards wait now. You will have seen all of them by \(day).")
            : L("\(new). You will have seen all of them by \(day).")
    }
}

extension Binding where Value == Int {
    var int32: Binding<Int32> {
        Binding<Int32> { Int32(clamping: wrappedValue) } set: { wrappedValue = Int($0) }
    }
}
