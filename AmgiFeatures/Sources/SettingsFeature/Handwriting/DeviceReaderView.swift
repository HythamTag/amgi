//
//  DeviceReaderView.swift
//  SettingsFeature
//

import Handwriting
import PencilKit
import Sharing
import SwiftUI
import Theme

/// The readers that work without internet, and a place to compare them.
struct DeviceReaderView: View {
    @Shared(.appStorage(ReaderSettings.Keys.model)) private var chosen = FormulaModel.standard
    @State private var strokes: [PKStroke] = []
    @State private var found: [FormulaModel: ReadLine] = [:]
    @State private var problem: String?
    @State private var isReading = false
    @Environment(\.palette) private var palette

    private var models: [FormulaModel] { FormulaModel.allCases.filter(\.isHere) }

    var body: some View {
        SettingsPage {
            modelSection
            if !models.isEmpty { trySection }
        }
        .navigationTitle(L("Reader on This iPad"))
        .navigationBarTitleDisplayMode(.inline)
        // Reads once the pen has rested for a moment.
        .task(id: strokes.count) {
            found = [:]
            problem = nil
            guard !strokes.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            await read()
        }
    }

    private var modelSection: some View {
        Section {
            ForEach(FormulaModel.allCases) { model in
                Button { $chosen.withLock { $0 = model } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                            Text(verbatim: model.name)
                                .foregroundStyle(palette.textPrimary)
                            Text(model.isHere ? "\(model.about) \(model.size.formatted(.byteCount(style: .file)))." : L("Not part of this version of the app."))
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        if chosen == model {
                            Image(systemName: "checkmark")
                                .foregroundStyle(palette.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!model.isHere)
                .accessibilityAddTraits(chosen == model ? .isSelected : [])
                .accessibilityIdentifier("handwriting.model.\(model.rawValue)")
            }
        } footer: {
            Text(L("Used without internet, or always if you want."))
        }
    }

    private var trySection: some View {
        Section {
            WritingBox(strokes: $strokes, colour: PaperTint.white.color(of: .blue))
                .frame(height: 170)
                .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
                .overlay {
                    if strokes.isEmpty {
                        Text("Write a formula here", bundle: .module)
                            .foregroundStyle(Color(uiColor: PaperTint.white.color(of: .word)))
                            .allowsHitTesting(false)
                    }
                }
            ForEach(models) { model in
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    Text(verbatim: model.name)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                    ZStack {
                        if let line = found[model] {
                            TypedLinesView(lines: [line], look: TypedLinesView.Look(
                                letters: .book, size: 20, ink: palette.textPrimary, mark: palette.warning, accent: palette.accent
                            ))
                        } else if isReading {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 80)
                }
            }
            if let problem { Text(problem).foregroundStyle(palette.danger) }
            Button(L("Write Another")) { strokes = [] }
                .disabled(strokes.isEmpty)
        } header: {
            Text(L("Try Them on My Writing"))
        }
    }

    private func read() async {
        isReading = true
        defer { isReading = false }
        let line = ReadLine(strokes: InkStroke.strokes(of: strokes))
        for model in models {
            do {
                let new = try await WritingReader(settings: ReaderSettings(place: .device, model: model)).read(line, as: .formula)
                guard !Task.isCancelled else { return }
                found[model] = new
            } catch is CancellationError {
                return
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
