//
//  OnlineReaderView.swift
//  SettingsFeature
//

import CoreGraphics
import Handwriting
import SwiftUI
import Theme

/// The token of the online reader, and what is sent to it.
struct OnlineReaderView: View {
    private enum Check: Equatable { case none, running, good, bad(String) }

    @State private var token = ""
    @State private var isSetUp = false
    @State private var check = Check.none
    @State private var confirmsRemoval = false
    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            aboutSection
            if isSetUp { readySection } else { tokenSection }
        }
        .navigationTitle(L("Online Reader"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isSetUp = OnlineToken.value != nil }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent(L("Reader"), value: "PaddleOCR")
            LabeledContent(L("From"), value: L("Baidu, China"))
            LabeledContent(L("Price"), value: L("Free, with a limit for each day"))
        } footer: {
            Text(L("Only the lines you turn into type are sent, as black ink on an empty page. Your name, your slides and your cards are never sent."))
        }
    }

    private var tokenSection: some View {
        Section {
            if let page = OnlineToken.page {
                Link(destination: page) { Label(L("Get a Token"), systemImage: "safari") }
            }
            SecureField(L("Paste the token here"), text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("handwriting.token")
            Button(L("Save")) { save() }
                .disabled(token.allSatisfy(\.isWhitespace))
        } header: {
            Text(L("Set It Up"))
        } footer: {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                if case .bad(let problem) = check { Text(problem).foregroundStyle(palette.danger) }
                Text(L("Sign in on that page and copy your access token. It stays in the keychain of this iPad."))
            }
        }
    }

    private var readySection: some View {
        Section {
            Button { Task { await tryIt() } } label: {
                HStack {
                    Text(L("Try It"))
                    Spacer()
                    switch check {
                    case .running: ProgressView()
                    case .good: Label(L("It works"), systemImage: "checkmark").foregroundStyle(palette.positive)
                    default: EmptyView()
                    }
                }
            }
            .disabled(check == .running)
            Button(L("Remove the Token…"), role: .destructive) { confirmsRemoval = true }
                .confirmationDialog(L("Remove the token?"), isPresented: $confirmsRemoval, titleVisibility: .visible) {
                    Button(L("Remove"), role: .destructive) {
                        OnlineToken.save(nil)
                        isSetUp = false
                        check = .none
                    }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text(L("Your formulas are then read on this iPad."))
                }
        } header: {
            Text(L("Ready"))
        } footer: {
            if case .bad(let problem) = check { Text(problem).foregroundStyle(palette.danger) } else { Text(L("Try It sends the small sum 1 + 1.")) }
        }
    }

    private func save() {
        guard OnlineToken.save(token) else {
            check = .bad(L("The token could not be saved. Try it once more."))
            return
        }
        token = ""
        isSetUp = true
        Task { await tryIt() }
    }

    private func tryIt() async {
        check = .running
        do {
            try await WritingReader.tryOnline()
            check = .good
        } catch {
            check = .bad(error.localizedDescription)
        }
    }
}
