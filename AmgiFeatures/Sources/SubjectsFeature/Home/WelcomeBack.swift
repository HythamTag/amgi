//
//  WelcomeBack.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
import AppShared
import DecksFeature
import Foundation
import SwiftUI
import Theme
import UI

/// After some days without study: not a wall of cards, but a choice.
struct WelcomeBack: View {
    /// How long someone was away, and how many cards wait from then.
    struct Away: Equatable {
        let days: Int
        let cards: Int
    }

    let away: Away
    let free: Set<Int>
    /// Counted from today; all should be seen again before.
    let exam: Int?
    let store: FolderStore

    @Environment(\.palette) private var palette
    @AppStorage("home.welcomedBack") private var answered = ""
    @State private var choosesDays = false

    private var today: String { StudyDay.today().date().formatted(.iso8601.year().month().day()) }

    var body: some View {
        if answered != today {
            question
                .sheet(isPresented: $choosesDays) { CatchUpSheet(cards: away.cards, free: free, exam: exam, onDone: done) }
        }
    }

    /// The message is above all screens: this view goes with its cards.
    private func done(_ steps: Int) {
        answered = today
        let answered = $answered
        store.note = .init(text: L("They come a few at a time now")) { [store] in
            answered.wrappedValue = ""
            Task {
                do { try await CatchUp().undo(steps) } catch { store.error = error.localizedDescription }
            }
        }
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text("Welcome back", bundle: .module)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("You were away for \(away.days) days. \(L("\(away.cards) cards wait from then.")) You don't have to do all of them today.", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
            }
            // One below the other on a phone, instead of names in two lines.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AmgiSpacing.sm) { answers }
                VStack(alignment: .leading, spacing: AmgiSpacing.sm) { answers }
            }
            .buttonBorderShape(.capsule)
        }
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.hero))
    }

    @ViewBuilder private var answers: some View {
        Button { choosesDays = true } label: { Text("Catch Up Slowly…", bundle: .module).lineLimit(1) }
            .buttonStyle(.amgiProminent)
            .accessibilityIdentifier("home.catchUp")
        Button { answered = today } label: { Text("Keep All for Today", bundle: .module).lineLimit(1) }
            .buttonStyle(.bordered)
    }
}

private struct CatchUpSheet: View {
    let cards: Int
    let free: Set<Int>
    let exam: Int?
    let onDone: (_ steps: Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var days: Int32
    @State private var isSaving = false
    @State private var error: String?

    /// A good start: about so many more cards on a day.
    private static let extra = 30

    init(cards: Int, free: Set<Int>, exam: Int?, onDone: @escaping (Int) -> Void) {
        self.cards = cards
        self.free = free
        self.exam = exam
        self.onDone = onDone
        let most = Self.most(exam)
        _days = State(initialValue: Int32(min(most, max(2, (cards + Self.extra - 1) / Self.extra))))
    }

    /// Never up to the exam itself.
    private static func most(_ exam: Int?) -> Int { max(2, min(21, exam.map { $0 / 2 } ?? 21)) }

    var body: some View {
        let days = max(1, Int(days))
        NavigationStack {
            Form {
                Section {
                    NumberRow(title: L("Over how many days?"), value: $days, range: 1...Int32(Self.most(exam)))
                    LabeledContent(L("More cards a day")) { Text((cards + days - 1) / days, format: .number).monospacedDigit() }
                    LabeledContent(L("Done on")) { Text(last(days)) }
                } footer: {
                    Text("The cards you would forget first come today. New cards come as always.", bundle: .module)
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Catch Up Slowly"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Start")) { Task { await start(days) } }
                        .disabled(isSaving)
                        .accessibilityIdentifier("home.catchUp.start")
                }
            }
        }
        .presentationDetents([.medium])
        .subjectError($error)
    }

    private func last(_ days: Int) -> String {
        StudyDay.today().adding(CatchUp.lastDay(count: cards, days: days, free: free)).name()
    }

    private func start(_ days: Int) async {
        isSaving = true
        defer { isSaving = false }
        do {
            let catchUp = CatchUp()
            onDone(try await catchUp.spread(try await catchUp.cards(), over: days, free: free))
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
