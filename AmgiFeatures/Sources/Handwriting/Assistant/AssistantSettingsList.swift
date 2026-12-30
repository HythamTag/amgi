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
    @Environment(\.palette) private var palette

    private let isInSheet: Bool
    private let onReady: () -> Void
    private let onHandOver: ((ChatApp) -> Void)?

    /// - Parameters:
    ///   - isInSheet: someone wanted an answer, and nobody can give one yet.
    ///   - onReady: somebody is set up when this page comes back.
    ///   - onHandOver: there is a question that can be asked in a chat.
    package init(isInSheet: Bool = false, onReady: @escaping () -> Void = {}, onHandOver: ((ChatApp) -> Void)? = nil) {
        self.isInSheet = isInSheet
        self.onReady = onReady
        self.onHandOver = onHandOver
    }

    package var body: some View {
        Form {
            if let onHandOver { chatSection(onHandOver) }
            Section {
                ForEach(AssistantKind.allCases) { kind in
                    NavigationLink {
                        switch kind {
                        case .computer: ComputerSetupView(isAsked: isInSheet)
                        case .gemini: GeminiSetupView(isAsked: isInSheet)
                        case .groq, .openRouter, .nvidia, .own: ServiceSetupView(kind, isAsked: isInSheet)
                        }
                    } label: {
                        LabeledContent {
                            Text(ready.contains(kind) ? L("Ready") : hint(of: kind))
                        } label: {
                            Label(kind.name, systemImage: kind.symbol)
                        }
                    }
                    .accessibilityIdentifier("assistant.\(kind.rawValue)")
                }
            } header: {
                if onHandOver != nil { Text(L("Answers Here in the App")) }
            } footer: {
                Text(isInSheet
                    ? L("Set up one of them once. After that, the AI Pen works on every page.")
                    : L("Take the AI Pen and circle anything on a page. Set up more than one: when nothing is left at the first, the next one answers by itself. Your computer and Gemini also read your formulas."))
            }
            .groupedRows()
            if ready.count > 1 {
                Section {
                    Picker(L("Ask First"), selection: Binding($first)) {
                        ForEach(ready) { Text($0.name).tag($0.rawValue) }
                    }
                } footer: {
                    Text(L("When it can't answer, the others are asked in the order of the list."))
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .navigationTitle(isInSheet ? L("Who Should Answer?") : L("AI Help"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ready = AssistantKind.allCases.filter(\.isSetUp)
            // The first choice may be gone.
            if let one = ready.first, !ready.contains(where: { $0.rawValue == first }) { $first.withLock { $0 = one.rawValue } }
            if !ready.isEmpty { onReady() }
        }
    }

    private func hint(of kind: AssistantKind) -> String {
        switch kind {
        case .computer, .own: L("Not set up")
        case .gemini, .groq, .openRouter, .nvidia: L("Free key")
        }
    }

    /// Works at once, with the plan that somebody has there.
    private func chatSection(_ onHandOver: @escaping (ChatApp) -> Void) -> some View {
        Section {
            ForEach(ChatApp.allCases) { chat in
                Button { onHandOver(chat) } label: {
                    HStack {
                        Text(chat.name).foregroundStyle(palette.textPrimary)
                        Spacer()
                        Image(systemName: "arrow.up.forward.app").foregroundStyle(palette.accent).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("chat.\(chat.rawValue)")
            }
        } header: {
            Text(L("Ask in a Chat, Without Setting Up"))
        } footer: {
            Text(L("Your question is copied as one picture, and the chat opens. Paste it there, copy the answer, and come back."))
        }
        .groupedRows()
    }
}
