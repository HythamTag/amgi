//
//  TeachView.swift
//  SettingsFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme

/// Copying formulas, so that the app sees them in someone's hand.
struct TeachView: View {
    @State private var number = 0
    @State private var strokes: [PKStroke] = []
    @State private var count = 0
    @State private var isSaving = false
    @State private var problem: String?
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    private var tex: String { TeachFormulas.all[number % TeachFormulas.all.count] }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            HStack(spacing: AmgiSpacing.md) {
                ProgressView(value: Double(min(count, LearnedStore.enough)), total: Double(LearnedStore.enough))
                    .tint(palette.positive)
                Text("\(count) of \(LearnedStore.enough)", bundle: .module)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
            }
            Text("Copy this", bundle: .module)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
            TypedLinesView(
                lines: [ReadLine(strokes: [], kind: .formula, signs: TeXSigns.split(tex).map { ReadSign($0) })],
                look: TypedLinesView.Look(letters: .book, ink: palette.textPrimary, mark: palette.warning, accent: palette.accent)
            )
            .frame(height: 110)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
            Text("Write here, as you always write", bundle: .module)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
            WritingBox(strokes: $strokes, colour: PaperTint.white.color(of: .blue))
                .frame(maxHeight: 320)
                .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
            HStack(spacing: AmgiSpacing.md) {
                Button(L("Write Again")) { strokes = [] }
                    .disabled(strokes.isEmpty)
                Button(L("Skip")) { next() }
                Spacer()
                Button(L("Next Formula")) { Task { await save() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(strokes.isEmpty || isSaving)
                    .accessibilityIdentifier("handwriting.teach.next")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Text(problem ?? L("Stop any time. The app also learns while you work."))
                .amgiFont(.caption)
                .foregroundStyle(problem == nil ? palette.textSecondary : palette.danger)
            Spacer(minLength: 0)
        }
        .padding(AmgiSpacing.lg)
        .background(palette.background)
        .navigationTitle(L("Teach It Faster"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            count = LearnedStore.shared.exampleCount
            number = count
        }
    }

    private func next() {
        strokes = []
        number += 1
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let tex = tex
        var line = ReadLine(strokes: InkStroke.strokes(of: strokes))
        // Without a reader on this iPad it is still a good sample.
        if let read = try? await WritingReader(settings: ReaderSettings(place: .device, model: ReaderSettings.current.model)).read(line, as: .formula) {
            line = read
        }
        do {
            try LearnedStore.shared.teach(line, tex: tex)
            problem = nil
            count += 1
            next()
        } catch {
            problem = error.localizedDescription
        }
    }
}
