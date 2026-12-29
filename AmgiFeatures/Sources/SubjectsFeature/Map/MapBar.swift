//
//  MapBar.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI

/// A question or a test, in the place of the pens. What can be done with a box
/// is in the menu beside it.
struct MapBar: View {
    let model: DocumentModel
    let map: MapModel
    let onTomorrow: (([Int64]) -> Void)?

    var body: some View {
        Group {
            if map.test != nil {
                MapTestBar(map: map, onDraw: drawFromMemory, onTomorrow: onTomorrow)
            } else if let question = map.question {
                MapDropBar(map: map, question: question)
            }
        }
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.bottom, AmgiSpacing.md)
    }

    private func drawFromMemory() {
        do { map.memory = try MemoryMap(of: model) } catch { model.saveError = error.localizedDescription }
    }
}

private struct MapBarLabel: View {
    let title: String
    let symbol: String

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Image(systemName: symbol)
                .amgiFont(.body)
                .frame(height: 22)
            Text(title)
                .amgiFont(.micro)
                .fixedSize()
        }
        .foregroundStyle(palette.textPrimary)
        .opacity(isEnabled ? 1 : 0.4)
        .padding(.horizontal, AmgiSpacing.sm)
        .frame(minWidth: 58, minHeight: 56)
        .contentShape(.rect)
    }
}

struct MapBarButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { MapBarLabel(title: title, symbol: symbol) }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(title)
    }
}

/// A box was dropped on another one. It waits where it was until this has an
/// answer.
private struct MapDropBar: View {
    let map: MapModel
    let question: MapModel.Question

    @Environment(\.palette) private var palette

    private var names: String {
        let moved = question.boxes.count == 1 ? name(question.boxes.first) : L("\(question.boxes.count) boxes")
        return L("\(moved) on \(name(question.target))")
    }

    private func name(_ id: UUID?) -> String {
        map.map[id]?.shownName ?? ""
    }

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Text(names)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(MapDropAnswer.allCases) { answer in
                    if map.canAnswer(question, answer) {
                        Button { map.answer(question, answer) } label: { label(answer) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("map.drop.\(answer)")
                    }
                }
            }
            Button(L("Cancel")) { map.question = nil }
                .frame(minHeight: 44)
        }
        .padding(AmgiSpacing.lg)
        .amgiMaterial(.regular, in: .rect(cornerRadius: AmgiRadius.card))
    }

    private func label(_ answer: MapDropAnswer) -> some View {
        let (title, detail, symbol) = switch answer {
        case .under: (L("Under It"), L("as a branch"), "list.bullet.indent")
        case .into: (L("Into It"), L("two become one"), "square.on.square")
        case .line: (L("Only a Line"), L("both stay"), "point.topleft.down.to.point.bottomright.curvepath")
        }
        return VStack(spacing: AmgiSpacing.xxs) {
            Image(systemName: symbol).foregroundStyle(palette.accent).frame(height: 24)
            Text(title).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
            Text(detail).amgiFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(minWidth: 104, minHeight: 80)
        .padding(.horizontal, AmgiSpacing.xs)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
        .accessibilityElement(children: .combine)
    }
}
