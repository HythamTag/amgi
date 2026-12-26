//
//  GeminiSetupView.swift
//  Handwriting
//

package import SwiftUI
import Theme
import UI

/// The key of Gemini, and what is sent there.
package struct GeminiSetupView: View {
    @State private var key = ""
    @State private var isSetUp = GeminiKey.value != nil
    @State private var couldNotSave = false
    @State private var confirmsRemoval = false
    @Environment(\.palette) private var palette

    private let isAsked: Bool

    /// - Parameter isAsked: somebody waits for an answer.
    package init(isAsked: Bool = false) { self.isAsked = isAsked }

    package var body: some View {
        Form {
            aboutSection
            if isSetUp {
                readySection
                if isAsked { GoOnButton() }
            } else {
                keySection
            }
        }
        .groupedPage()
        .navigationTitle(AssistantKind.gemini.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var aboutSection: some View {
        Section {
            LabeledContent(L("Who Answers"), value: "Gemini")
            LabeledContent(L("From"), value: "Google")
            LabeledContent(L("Price"), value: L("Free, with a limit for each day"))
        } footer: {
            Text(L("Only the piece you mark and your question are sent to Google. The app asks Google not to keep them."))
        }
        .groupedRows()
    }

    private var keySection: some View {
        Section {
            if let page = GeminiKey.page {
                Link(destination: page) { Label(L("Get a Free Key"), systemImage: "safari") }
            }
            SecureField(L("Paste the key here"), text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("gemini.key")
            Button(L("Save")) {
                isSetUp = GeminiKey.save(key)
                couldNotSave = !isSetUp
                key = ""
            }
            .disabled(key.allSatisfy(\.isWhitespace))
        } header: {
            Text(L("Set It Up"))
        } footer: {
            if couldNotSave {
                Text(L("The key could not be saved. Try it once more.")).foregroundStyle(palette.danger)
            } else {
                Text(L("Sign in on that page with your Google account and copy the key. It stays in the keychain of this iPad."))
            }
        }
        .groupedRows()
    }

    private var readySection: some View {
        Section {
            AssistantCheckRow(kind: .gemini)
            Button(L("Remove the Key…"), role: .destructive) { confirmsRemoval = true }
                .confirmationDialog(L("Remove the key?"), isPresented: $confirmsRemoval, titleVisibility: .visible) {
                    Button(L("Remove"), role: .destructive) {
                        GeminiKey.save(nil)
                        isSetUp = false
                    }
                    Button(L("Cancel"), role: .cancel) {}
                }
        } header: {
            Text(L("Ready"))
        }
        .groupedRows()
    }
}
