//
//  CustomStudySheet.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import SwiftUI
import Theme
import UI

/// Study beyond today's plan: more cards from the deck, or a separate session
/// of cards picked by what happened to them.
struct CustomStudySheet: View {
    let deckId: DeckID
    /// Called with the deck of a new session, or nil when only a limit changed.
    let onStart: (DeckID?) -> Void

    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var kind = Kind.new
    @State private var amounts = Kind.defaults
    @State private var tags: Set<String> = []
    @State private var defaults: CustomStudyDefaults?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Picker(L("Study"), selection: $kind) {
                            ForEach(Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section {
                        NumberRow(title: kind.amountTitle, value: amount, range: 1...9999)
                    } footer: {
                        Text(footer)
                    }
                    if kind == .random, let all = defaults?.tags, !all.isEmpty { tagSection(all) }
                }
                .groupedRows()
            }
            .groupedPage()
            .disabled(isWorking)
            .navigationTitle(L("Study More"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(kind.createsSession ? L("Start") : L("Add")) { Task { await start() } }
                        .disabled(isWorking)
                }
            }
            .alert(
                L("That didn't work"),
                isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
                presenting: errorMessage
            ) { _ in
                Button(L("OK")) {}
            } message: { message in
                Text(message)
            }
        }
        .task { defaults = try? await deckClient.customStudyDefaults(deckId) }
    }

    private var amount: Binding<Int32> {
        Binding { amounts[kind] ?? 1 } set: { amounts[kind] = $0 }
    }

    private func tagSection(_ all: [String]) -> some View {
        Section {
            ForEach(all, id: \.self) { tag in
                Button {
                    tags.formSymmetricDifference([tag])
                } label: {
                    HStack {
                        Text(tag.replacing("::", with: " › "))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        if tags.contains(tag) { Image(systemName: "checkmark") }
                    }
                }
                .accessibilityAddTraits(tags.contains(tag) ? .isSelected : [])
            }
        } header: {
            Text(L("Only Cards With These Tags"))
        }
    }

    private var footer: String {
        switch kind {
        case .new: L("This deck still has \(defaults?.availableNew ?? 0) new cards. Tomorrow you get the usual number again.")
        case .reviews: L("\(defaults?.availableReviews ?? 0) cards are waiting in this deck. Tomorrow you get the usual number again.")
        case .forgotten: L("Cards you did not know. Their dates stay as they are.")
        case .ahead: L("Cards that would come in the next days. Your answers give them a new date.")
        case .preview: L("New cards you added in the last days. Their dates stay as they are.")
        case .random: L("Any cards of this deck, mixed. Their dates stay as they are.")
        }
    }

    private func start() async {
        isWorking = true
        defer { isWorking = false }
        do {
            onStart(try await deckClient.customStudy(deckId, kind.study(Int(amounts[kind] ?? 1), tags: tags.sorted())))
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension CustomStudySheet {
    enum Kind: CaseIterable {
        case new, reviews, forgotten, ahead, preview, random

        static let defaults: [Kind: Int32] = [
            .new: 10, .reviews: 50, .forgotten: 1, .ahead: 1, .preview: 1, .random: 100,
        ]

        var createsSession: Bool { study(1, tags: []).createsSession }

        var title: String {
            switch self {
            case .new: L("More New Cards Today")
            case .reviews: L("More Cards to Repeat Today")
            case .forgotten: L("Cards I Forgot")
            case .ahead: L("Cards of the Next Days")
            case .preview: L("A First Look at New Cards")
            case .random: L("Mixed Cards Before an Exam")
            }
        }

        var amountTitle: String {
            switch self {
            case .new, .reviews, .random: L("How Many Cards")
            case .forgotten, .ahead, .preview: L("How Many Days")
            }
        }

        func study(_ amount: Int, tags: [String]) -> CustomStudy {
            switch self {
            case .new: .moreNew(amount)
            case .reviews: .moreReviews(amount)
            case .forgotten: .forgotten(days: amount)
            case .ahead: .ahead(days: amount)
            case .preview: .previewNew(days: amount)
            case .random: .cram(limit: amount, tags: tags)
            }
        }
    }
}

#if DEBUG
#Preview {
    withDependencies {
        $0.deckClient = .previewValue
    } operation: {
        CustomStudySheet(deckId: DeckID(1)) { _ in }
    }
}
#endif
