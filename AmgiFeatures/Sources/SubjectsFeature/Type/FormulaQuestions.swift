//
//  FormulaQuestions.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import Observation
import PencilKit
import SwiftUI
import Theme
import UIKit

/// Writing that could be one of several formulas of the cards. Someone says
/// which one with a tap, whenever they like: it never stops the pen.
@Observable @MainActor
final class FormulaQuestions {
    struct Question: Identifiable {
        let id = UUID()
        let picture: UIImage?
        let formulas: [String]
        /// The writing can be gone by now.
        let isThere: () -> Bool
        let onPick: (String) -> Void
        let onNone: () -> Void

        init(strokes: [PKStroke], formulas: [String], isThere: @escaping () -> Bool, onPick: @escaping (String) -> Void, onNone: @escaping () -> Void = {}) {
            picture = PKDrawing(strokes: strokes).picture()
            self.formulas = formulas
            self.isThere = isThere
            self.onPick = onPick
            self.onNone = onNone
        }
    }

    private var all: [Question] = []
    /// Small while someone writes.
    private(set) var isOpen = false
    /// They were open, and someone wrote on.
    @ObservationIgnored private var seen: Set<UUID> = []
    @ObservationIgnored private var moved = Date.distantPast

    var question: Question? { all.first { $0.isThere() } }

    func ask(_ question: Question) {
        guard !question.formulas.isEmpty else { return }
        all.removeAll { !$0.isThere() }
        all.append(question)
        if Date.now.timeIntervalSince(moved) > 1.5 { isOpen = true }
    }

    func penMoves() {
        moved = .now
        guard isOpen else { return }
        isOpen = false
        if let question { seen.insert(question.id) }
    }

    func penRests() {
        if let question, !seen.contains(question.id) { isOpen = true }
    }

    func open() { isOpen = true }

    func pick(_ tex: String) {
        guard let question else { return }
        drop(question)
        question.onPick(tex)
    }

    /// It stays as it was written.
    func pickNone() {
        guard let question else { return }
        drop(question)
        question.onNone()
    }

    private func drop(_ question: Question) { all.removeAll { $0.id == question.id } }
}

/// The question at the lower edge of the paper.
struct FormulaQuestionBar: View {
    let questions: FormulaQuestions

    @Environment(\.palette) private var palette

    var body: some View {
        if let question = questions.question {
            if questions.isOpen { card(question) } else { small }
        }
    }

    private var small: some View {
        HStack(spacing: 0) {
            Button(action: questions.open) {
                Label(L("Is it one of these?"), systemImage: "function")
                    .amgiFont(.body)
                    .padding(.leading, AmgiSpacing.lg)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("formula.question.open")
            close
        }
        .foregroundStyle(palette.textPrimary)
        .buttonStyle(.plain)
        .paperBar(in: .capsule)
    }

    private var close: some View {
        Button(action: questions.pickNone) {
            Image(systemName: "xmark")
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(L("Dismiss Handwriting Suggestion"))
        .accessibilityIdentifier("formula.question.none")
    }

    private func card(_ question: FormulaQuestions.Question) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            HStack(spacing: AmgiSpacing.md) {
                if let picture = question.picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 160, maxHeight: 44)
                        .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.small))
                        .accessibilityLabel(L("My Writing"))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Is it one of these?", bundle: .module)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    Text("From my cards", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
                close
            }
            KnownFormulaPicker(question.formulas) { questions.pick($0) }
                .id(question.id)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: 460)
        .paperBar(in: .rect(cornerRadius: AmgiRadius.card))
        .padding(.horizontal, AmgiSpacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("formula.question")
    }
}
