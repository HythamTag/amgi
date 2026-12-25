//
//  FoundBar.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// What someone looked for in a document, and at which place they are.
struct FoundWords: Equatable {
    let words: String
    let hits: [SearchHit]
    var place: Int

    var hit: SearchHit? { hits.indices.contains(place) ? hits[place] : nil }

    /// After the last one it starts again.
    mutating func step(_ step: Int) {
        guard !hits.isEmpty else { return }
        place = (place + step + hits.count) % hits.count
    }
}

/// Goes from one place to the next without the list of all.
struct FoundBar: View {
    let model: DocumentModel
    let found: FoundWords
    let onList: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onList) {
                HStack(spacing: AmgiSpacing.sm) {
                    Text(verbatim: "“\(found.words)”")
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text("\(found.place + 1) of \(found.hits.count)", bundle: .module)
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize()
                }
                .amgiFont(.body)
                .frame(maxWidth: 320, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("Shows all places"))
            .accessibilityIdentifier("found.list")
            Group {
                Button(L("Previous"), systemImage: "chevron.up") { model.showFound(-1) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button(L("Next"), systemImage: "chevron.down") { model.showFound(1) }
                    .keyboardShortcut("g", modifiers: .command)
                    .accessibilityIdentifier("found.next")
            }
            .disabled(found.hits.count < 2)
            .frame(width: 44, height: 44)
            Button(L("Close"), systemImage: "xmark") { model.setFound(nil) }
                .foregroundStyle(palette.textSecondary)
                .frame(width: 44, height: 44)
                .accessibilityIdentifier("found.close")
        }
        .labelStyle(.iconOnly)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.xs)
        .amgiMaterial(.regular, in: .capsule)
        .padding(.top, AmgiSpacing.md)
    }
}

extension DocumentModel {
    /// - Parameter goes: not when the place is in sight already.
    func setFound(_ new: FoundWords?, goes: Bool = true) {
        found = new
        map?.found = new.map { Set($0.hits.compactMap(\.box)) }.flatMap { $0.isEmpty ? nil : $0 }
        guard goes, let hit = new?.hit else { return }
        go(to: hit.page, rect: hit.rect, box: hit.box, derivation: hit.derivation)
    }

    func showFound(_ step: Int) {
        guard var new = found else { return }
        new.step(step)
        setFound(new)
    }
}
