//
//  ExamStartSheet.swift
//  SubjectsFeature
//

import AnkiBackend
import AppShared
import Foundation
import PDFKit
import SwiftUI
import Synchronization
import Theme
import UI

/// Before an exam or a worksheet is solved: how much time, and where the
/// solution is.
struct ExamStartSheet: View {
    let file: SubjectFile
    let subject: Subject
    let files: SubjectFiles
    /// Called when this sheet can close, with an exam that is ready.
    let onStart: (ExamRun) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var outline: ExamOutline?
    @State private var hasLimit = true
    @State private var minutes: Int32 = 60
    @State private var solution: SubjectFile.ID?
    /// The empty sheet for the answers that belongs to it.
    @State private var paper: SubjectFile?
    @State private var usesPaper = true
    @State private var documents: [SubjectFile] = []
    @State private var showsAnswers = false
    @State private var tries: [KeptTry] = []
    @State private var deleting: KeptTry?
    @State private var error: String?

    private var unfinished: KeptTry? { tries.first { $0.exam.handedIn == nil } }

    var body: some View {
        NavigationStack {
            Form {
                if let unfinished {
                    Section {
                        Button(L("Go On With It"), systemImage: "play.fill") { open(unfinished) }
                            .accessibilityIdentifier("exam.resume")
                    } footer: {
                        Text("You started this one and did not hand it in. \(ExamText.used(unfinished.exam))", bundle: .module)
                    }
                    .groupedRows()
                }
                newTry
                if !tries.isEmpty { earlier }
            }
            .groupedPage()
            .navigationTitle(file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Start")) { start() }
                        .disabled(outline == nil || (hasLimit && minutes < 1))
                        .accessibilityIdentifier("exam.start")
                }
            }
        }
        .task { await load() }
        .alert(
            L("Delete this try?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { kept in
            Button(L("Delete"), role: .destructive) { delete(kept) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("What you wrote in it is gone then. The sheet itself stays.", bundle: .module)
        }
        .subjectError($error)
    }

    // MARK: New

    @ViewBuilder
    private var newTry: some View {
        Section {
            Toggle(L("Only a Certain Time"), isOn: $hasLimit)
                .accessibilityIdentifier("exam.limit")
            if hasLimit { NumberRow(title: L("Minutes"), value: $minutes, range: 1...600) }
            if paper != nil {
                Toggle(L("Write on Its Answer Sheet"), isOn: $usesPaper)
                    .accessibilityIdentifier("exam.answers")
            }
            Picker(L("Solution"), selection: $solution) {
                Text("None", bundle: .module).tag(SubjectFile.ID?.none)
                ForEach(documents) { Text($0.name).tag(SubjectFile.ID?.some($0.id)) }
            }
            .pickerStyle(.navigationLink)
        } header: {
            Text(tries.isEmpty ? L("On Clean Pages") : L("Once More"))
        } footer: {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                if let outline { Text(ExamText.found(outline)) }
                if showsAnswers { Text("Careful: the name of this sheet says that the answers are on it.", bundle: .module) }
                if paper != nil, usesPaper { Text("The questions lie beside the answer sheet, as in the real exam.", bundle: .module) }
                Text("You write on a clean copy. The PDF and what you wrote on it before stay as they are.", bundle: .module)
            }
        }
        .groupedRows()
    }

    private func deleteButton(_ kept: KeptTry) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { deleting = kept }
    }

    private var earlier: some View {
        Section {
            ForEach(tries) { kept in
                HStack(spacing: 0) {
                    Button { open(kept) } label: { TryRow(exam: kept.exam) }
                        .buttonStyle(.plain)
                    MoreMenu(for: TryRow.name(of: kept.exam)) { deleteButton(kept) }
                }
                .swipeActions(allowsFullSwipe: false) { deleteButton(kept) }
                .contextMenu { deleteButton(kept) }
            }
        } header: {
            Text("Earlier Tries", bundle: .module)
        }
        .groupedRows()
    }

    // MARK: Actions

    private func load() async {
        tries = files.tries(of: file, in: subject)
        documents = files.contents(of: subject).documents
        let sheets = ExamSheets(documents)
        showsAnswers = sheets.showsAnswers(file)
        solution = (sheets.solution(for: file) ?? (showsAnswers ? file : nil))?.id
        paper = sheets.paper(for: file)
        let found = await ExamPages.outline(of: file.url)
        guard !Task.isCancelled else { return }
        if let found = found.minutes { minutes = Int32(clamping: found) }
        outline = found
    }

    private func start() {
        guard let outline else { return }
        let exam = ExamTry(
            minutes: hasLimit ? Int(minutes) : nil,
            questions: outline.exercises.map { .init(title: $0.title, page: $0.page, points: $0.points ?? 5) }, solution: solution,
            answers: usesPaper ? paper?.id : nil
        )
        let kept = KeptTry(place: files.newPlace(for: exam, on: file, in: subject), exam: exam, sheet: file)
        do {
            try kept.place.save(exam)
            open(kept)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func open(_ kept: KeptTry) {
        onStart(ExamRun(kept, in: subject))
        dismiss()
    }

    private func delete(_ kept: KeptTry) {
        do { try files.delete(kept) } catch { self.error = error.localizedDescription }
        tries = files.tries(of: file, in: subject)
    }
}

/// Reads the text of a sheet away from the screen.
enum ExamPages {
    /// It takes a moment, and many places want to know the same.
    private static let known = Mutex<[String: ExamOutline]>([:])

    static func outline(of url: URL) async -> ExamOutline {
        let found = try? await backendOffload { () -> ExamOutline? in
            let changed = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            let key = "\(url.path) \(changed?.timeIntervalSince1970 ?? 0)"
            if let outline = known.withLock({ $0[key] }) { return outline }
            // One with a password can be open the next time.
            guard let pdf = PDFDocument.readable(url) else { return nil }
            let outline = ExamReader.read((0..<pdf.pageCount).map { page in autoreleasepool { pdf.page(at: page)?.string ?? "" } })
            known.withLock { $0[key] = outline }
            return outline
        }
        return found ?? ExamOutline()
    }
}

extension ExamText {
    /// Honest when the app did not find everything.
    static func found(_ outline: ExamOutline) -> String {
        guard !outline.exercises.isEmpty else {
            return L("The app found no exercises on this sheet. You can add them when you count your points.")
        }
        let count = L("\(outline.exercises.count) exercises")
        guard outline.points > 0 else { return L("Found on the sheet: \(count), without points.") }
        let points = outline.points.pointsText
        guard outline.isIncomplete, let total = outline.total else { return L("Found on the sheet: \(count), \(points).") }
        return L("Found on the sheet: \(count), \(points). The sheet itself says \(total.points). You can correct that when you count your points.")
    }

    /// "1 hour, 32 minutes are left."
    @MainActor
    static func left(_ run: ExamRun) -> String {
        guard let left = run.clock.left() else { return "" }
        guard left >= 60 else { return L("The time is over.") }
        return L("Time left: \(Duration.seconds(left).formatted(.units(allowed: [.hours, .minutes], width: .wide))).")
    }

    static func used(_ exam: ExamTry) -> String {
        let used = Int(exam.seconds / 60)
        return exam.minutes.map { L("\(used) of \($0) minutes are used.") } ?? L("\(L("\(used) minutes")) so far.")
    }

    static func result(_ exam: ExamTry) -> String {
        if exam.handedIn == nil { return L("Not finished") }
        guard exam.isChecked else { return L("Not checked yet") }
        return L("\(exam.got.points) of \(exam.points.points) points")
    }
}

/// One try in a list: when, how long, and how good.
struct TryRow: View {
    let exam: ExamTry
    var title: String?

    @Environment(\.palette) private var palette

    static func name(of exam: ExamTry) -> String { exam.started.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title ?? Self.name(of: exam))
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
            if let percent = exam.percent { PercentText(percent: percent) }
            Image(systemName: "chevron.forward")
                .imageScale(.small)
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var detail: String {
        let used = L("\(max(Int(exam.seconds / 60), 1)) minutes")
        let day = title == nil ? "" : exam.started.formatted(.dateTime.day().month(.abbreviated)) + ", "
        return (exam.part.map { $0 + ", " } ?? "") + day + ExamText.result(exam) + ", " + (exam.isStopped ? L("stopped after \(used)") : used)
    }
}
