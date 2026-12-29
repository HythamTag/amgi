//
//  LectureMapSheet.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// Makes the map of a lecture. It can start with the titles of the slides and
/// the cards that belong to them.
struct LectureMapSheet: View {
    let model: DocumentModel
    let maps: SubjectMaps
    let onMade: (SubjectFile) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var outline: LectureOutline?
    @State private var hasRead = false
    /// By the first page of a topic: a title can be there twice.
    @State private var left: Set<Int> = []
    @State private var withCards = true
    @State private var error: String?

    private var topics: [LectureOutline.Topic] { outline?.topics ?? [] }

    /// Without those that were left out.
    private var chosen: [LectureOutline.Topic] {
        topics.compactMap { topic in
            var topic = topic
            topic.below.removeAll { left.contains(key(of: $0)) }
            return left.contains(key(of: topic)) ? nil : topic
        }
    }

    private var boxCount: Int { chosen.reduce(0) { $0 + 1 + $1.below.count } }
    private var cardCount: Int { Set((model.cards?.pages ?? [:]).values.joined()).count }

    var body: some View {
        NavigationStack {
            Group {
                if !hasRead {
                    ProgressView(L("Reading the slides…")).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    list
                }
            }
            .background(palette.background)
            .navigationTitle(L("Map of This Lecture"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Make Map"), action: make)
                        .disabled(!hasRead)
                        .accessibilityIdentifier("lecture.map.make")
                }
            }
        }
        .task {
            outline = await LectureReader.shared.outline(of: model.file.url)
            if !Task.isCancelled { hasRead = true }
        }
        .subjectError($error)
    }

    private var list: some View {
        List {
            Section {
                if cardCount > 0 {
                    Toggle(isOn: $withCards) {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text("Cards in their boxes", bundle: .module)
                            Text("\(cardCount) cards belong to these slides", bundle: .module)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("lecture.map.cards")
                }
                if !topics.isEmpty {
                    LabeledContent(L("Boxes")) { Text(boxCount, format: .number).monospacedDigit() }
                    Button(left.isEmpty ? L("Start Without Topics") : L("Choose All Topics")) {
                        left = left.isEmpty ? Set((topics + topics.flatMap(\.below)).map(key)) : []
                    }
                }
            } footer: {
                Text(topics.isEmpty
                    ? L("No titles were found on the slides, so the map starts with one box in the middle.")
                    : L("These topics are on the slides. Take out what you don't need. You can move, change and add everything later."))
            }
            .groupedRows()
            ForEach(Array(topics.enumerated()), id: \.offset) { _, topic in
                if topic.below.isEmpty {
                    row(topic).groupedRows()
                } else {
                    Section {
                        row(topic)
                        if !left.contains(key(of: topic)) {
                            ForEach(Array(topic.below.enumerated()), id: \.offset) { row($0.element).padding(.leading, AmgiSpacing.xl) }
                        }
                    }
                    .groupedRows()
                }
            }
        }
        .groupedPage()
    }

    private func key(of topic: LectureOutline.Topic) -> Int { topic.pages.first ?? -1 - (topic.allPages.min() ?? 0) }

    private func row(_ topic: LectureOutline.Topic) -> some View {
        let isLeft = left.contains(key(of: topic))
        return Button { left.formSymmetricDifference([key(of: topic)]) } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isLeft ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(isLeft ? palette.textTertiary : palette.accent)
                Text(topic.title)
                    .foregroundStyle(isLeft ? palette.textSecondary : palette.textPrimary)
                Spacer(minLength: 0)
                if let page = topic.allPages.min() {
                    Text("page \(page + 1)", bundle: .module).foregroundStyle(palette.textSecondary)
                }
            }
            .amgiFont(topic.below.isEmpty ? .body : .bodyEmphasis)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isLeft ? [] : .isSelected)
    }

    private func make() {
        do {
            let source = model.source(page: 0)
            // What points at this document needs its name on disk.
            model.save()
            // Those of an own page belong to the slide in front of it.
            let all = withCards ? model.cards?.pages ?? [:] : [:]
            let cards = Dictionary(all.sorted { $0.key < $1.key }.map { (model.index.slide(at: $0), $1.map(\.rawValue)) }, uniquingKeysWith: +)
            let chosen = chosen
            let file = try maps.create(model.file.name) { map in
                map.about = source
                map.add(chosen, of: source, cards: cards)
                // Many branches on one side would be a very long way down.
                if chosen.count > 10 { map.shape = .bothSides }
            }
            dismiss()
            onMade(file)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
