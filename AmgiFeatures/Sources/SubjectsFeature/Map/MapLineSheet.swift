//
//  MapLineSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// What a line between two boxes says.
struct MapLineSheet: View {
    let map: MapModel

    @State private var line: MapLine
    @State private var isGone = false
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    /// One that leads to a box has nothing but its words.
    private var isBranch: Bool { map.map[line.id] != nil }

    init(map: MapModel, line: MapLine) {
        self.map = map
        _line = State(initialValue: line)
    }

    /// What most lines say.
    private var suggestions: [String] {
        [L("leads to"), L("uses"), L("proof of"), L("opposite of"), L("special case of"), L("example"), L("same idea")]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Such as “leads to”"), text: $line.words)
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit { dismiss() }
                        .accessibilityIdentifier("map.line.words")
                    ScrollView(.horizontal) {
                        HStack(spacing: AmgiSpacing.sm) {
                            ForEach(suggestions, id: \.self) { words in
                                Button(words) { line.words = words }.buttonStyle(.bordered)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                } header: {
                    Text(verbatim: "\(name(line.from))  \(sign)  \(name(line.to))")
                }
                .groupedRows()
                if !isBranch { rest }
            }
            .groupedPage()
            .navigationTitle(L("Line"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isTyping = line.words.isEmpty }
        .onDisappear(perform: save)
    }

    @ViewBuilder
    private var rest: some View {
        Section {
            Picker(L("Arrow"), selection: $line.arrow) {
                Text("None", bundle: .module).tag(MapLine.Arrow.none)
                Text("One Way", bundle: .module).tag(MapLine.Arrow.oneWay)
                Text("Both Ways", bundle: .module).tag(MapLine.Arrow.bothWays)
            }
            if line.arrow == .oneWay {
                Button(L("Turn Around"), systemImage: "arrow.left.arrow.right") { (line.from, line.to) = (line.to, line.from) }
            }
        }
        .groupedRows()
        Section {
            Button(L("Delete Line"), systemImage: "trash", role: .destructive) {
                isGone = true
                dismiss()
            }
            .foregroundStyle(palette.danger)
        }
        .groupedRows()
    }

    private var sign: String {
        switch line.arrow {
        case .none: "–"
        case .oneWay: "→"
        case .bothWays: "↔"
        }
    }

    private func name(_ id: UUID) -> String { map.map[id]?.shownName ?? "" }

    private func save() {
        var new = line
        new.words = new.words.trimmingCharacters(in: .whitespacesAndNewlines)
        map.change { map in
            guard map[new.id] == nil else { return map.name(line: new.id, new.words) }
            guard let place = map.lines.firstIndex(where: { $0.id == new.id }) else { return }
            if isGone { map.lines.remove(at: place) } else { map.lines[place] = new }
        }
    }
}
