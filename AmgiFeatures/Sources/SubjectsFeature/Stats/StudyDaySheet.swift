//
//  StudyDaySheet.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
import SwiftUI
import Theme
import UI

/// What was done on one day, and what was missed.
struct StudyDaySheet: View {
    @State var day: Int
    let record: StudyRecord
    let rows: [StatsModel.Row]
    /// Studies these cards once the sheet is gone.
    let onStudy: ([CardID]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var model = StudyDayModel()

    var body: some View {
        NavigationStack {
            List {
                if model.isLoaded {
                    Group {
                        answers
                        if model.parts.count > 1 || model.parts.first?.cards != model.cards { subjects }
                        if !model.missed.isEmpty { missed }
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .overlay {
                if !model.isLoaded {
                    ProgressView()
                } else if let error = model.error {
                    ContentUnavailableView(L("That didn't work"), systemImage: "exclamationmark.triangle", description: Text(error))
                }
            }
            .navigationTitle(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close"), systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    step(-1, L("Study Day Before"), symbol: "chevron.left")
                    step(1, L("Study Day After"), symbol: "chevron.right")
                }
            }
        }
        .task(id: day) { await model.load(day, rows: rows) }
    }

    private var date: Date { StudyDay.today().adding(day).date() }

    private func step(_ step: Int, _ title: String, symbol: String) -> some View {
        Button(title, systemImage: symbol) { day = record.neighbour(of: day, step: step) ?? day }
            .disabled(record.neighbour(of: day, step: step) == nil)
            .accessibilityIdentifier(step < 0 ? "day.before" : "day.after")
    }

    private var answers: some View {
        Section {
            HStack(spacing: AmgiSpacing.sm) {
                tile(model.byAnswer[0], L("Again"), palette.danger)
                tile(model.byAnswer[1], L("Hard"), palette.warning)
                tile(model.byAnswer[2], L("Good"), palette.positive)
                tile(model.byAnswer[3], L("Easy"), palette.info)
            }
        } header: {
            Text("\(L("\(model.cards) cards")) in \(StudyTime.text(minutes: record.minutes(on: day)))", bundle: .module)
        } footer: {
            Text("A card that was missed first and then right counts twice.", bundle: .module)
        }
    }

    private func tile(_ count: Int, _ title: String, _ color: Color) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Text(count, format: .number)
                .amgiFont(.sectionHeading)
                .foregroundStyle(palette.textPrimary)
            Text(title)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AmgiSpacing.md)
        .background(color.opacity(0.16), in: .rect(cornerRadius: AmgiRadius.control))
        .accessibilityElement(children: .combine)
    }

    private var subjects: some View {
        Section {
            ForEach(model.parts) { part in
                LabeledContent(part.name) { Text("\(L("\(part.cards) cards")), \(part.right) % right", bundle: .module) }
            }
        }
    }

    private var missed: some View {
        Section(L("Missed on This Day")) {
            ForEach(Array(model.questions.enumerated()), id: \.offset) { Text($0.element).lineLimit(2) }
            Button(L("Study the \(model.missed.count) Missed"), systemImage: "play.fill") {
                onStudy(model.missed)
                dismiss()
            }
            .accessibilityIdentifier("day.study")
        }
    }
}
