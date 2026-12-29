//
//  PDFPasswordView.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// In place of the pages of a PDF that is locked.
struct PDFPasswordView: View {
    let model: DocumentModel

    @Environment(\.palette) private var palette
    @State private var password = ""
    @State private var isShown = false
    @State private var keeps = true
    @State private var isWrong = false
    @FocusState private var isTyping: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: AmgiSpacing.lg) {
                Image(systemName: "lock.doc")
                    .font(.system(size: 44))
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                VStack(spacing: AmgiSpacing.xs) {
                    Text("This PDF Has a Password", bundle: .module)
                        .amgiFont(.sectionHeading)
                        .foregroundStyle(palette.textPrimary)
                    Text("You find it where you got the file, such as the page of the course.", bundle: .module)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                }
                .multilineTextAlignment(.center)
                field
                if isWrong {
                    Label(L("That is not the password. Look at capital letters too."), systemImage: "exclamationmark.circle.fill")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.danger)
                        .accessibilityIdentifier("password.wrong")
                }
                Toggle(isOn: $keeps) {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text("Remember it on this iPad", bundle: .module).foregroundStyle(palette.textPrimary)
                        Text("Other files with the same password open by themselves then.", bundle: .module)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Button(L("Open"), action: open)
                    .buttonStyle(AmgiPrimaryButtonStyle())
                    .disabled(password.isEmpty)
                    .accessibilityIdentifier("password.open")
            }
            .frame(maxWidth: 420)
            .padding(AmgiSpacing.xl)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Behind the keyboard too, or there is a white piece while it comes.
        .background { palette.background.ignoresSafeArea() }
        .onAppear { isTyping = true }
        .onChange(of: password) { isWrong = false }
    }

    private var field: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Group {
                if isShown {
                    TextField(L("Password"), text: $password)
                } else {
                    SecureField(L("Password"), text: $password)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($isTyping)
            .submitLabel(.go)
            .onSubmit(open)
            .accessibilityIdentifier("password.field")
            Button(isShown ? L("Hide Password") : L("Show Password"), systemImage: isShown ? "eye.slash" : "eye") {
                isShown.toggle()
                isTyping = true
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(palette.textSecondary)
            .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.leading, AmgiSpacing.md)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
        .overlay { RoundedRectangle(cornerRadius: AmgiRadius.control).strokeBorder(isWrong ? palette.danger : palette.border) }
    }

    private func open() {
        guard !password.isEmpty else { return }
        isWrong = !model.unlock(with: password, keeps: keeps)
    }
}
