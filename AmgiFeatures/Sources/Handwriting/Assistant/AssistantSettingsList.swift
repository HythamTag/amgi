//
//  AssistantSettingsList.swift
//  Handwriting
//

import Sharing
package import SwiftUI
import Theme
import UI

/// Who can answer, and who is asked first.
package struct AssistantSettingsList: View {
    @Shared(.appStorage(AssistantKind.key)) private var first = AssistantKind.computer.rawValue
    @State private var ready: [AssistantKind] = []

    private let isInSheet: Bool
    private let onReady: () -> Void

    /// - Parameters:
    ///   - isInSheet: someone wanted an answer, and nobody can give one yet.
    ///   - onReady: somebody is set up when this page comes back.
    package init(isInSheet: Bool = false, onReady: @escaping () -> Void = {}) {
        self.isInSheet = isInSheet
        self.onReady = onReady
    }

    package var body: some View {
        Form {
            Section {
                ForEach(AssistantKind.allCases) { kind in
                    NavigationLink {
                        switch kind {
                        case .computer: ComputerSetupView(isAsked: isInSheet)
                        case .gemini: GeminiSetupView(isAsked: isInSheet)
                        }
                    } label: {
                        LabeledContent {
                            Text(ready.contains(kind) ? L("Ready") : L("Not set up"))
                        } label: {
                            Label(kind.name, systemImage: kind.symbol)
                        }
                    }
                    .accessibilityIdentifier("assistant.\(kind.rawValue)")
                }
            } footer: {
                Text(isInSheet
                    ? L("Set up one of them once. After that, Explain, Solve and Ask work on every page.")
                    : L("Loop anything on a page and choose Explain, Solve or Ask. Both can also read your formulas when you turn writing into type."))
            }
            .groupedRows()
            if ready.count > 1 {
                Section {
                    Picker(L("Ask First"), selection: Binding($first)) {
                        ForEach(AssistantKind.allCases) { Text($0.name).tag($0.rawValue) }
                    }
                } footer: {
                    Text(L("When it can't be reached, the other one answers."))
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .navigationTitle(isInSheet ? L("Who Should Answer?") : L("Explain and Solve"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ready = AssistantKind.allCases.filter(\.isSetUp)
            if !ready.isEmpty { onReady() }
        }
    }
}
