//
//  LoginSheet.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import SwiftUI
import Theme
import AnkiClients
import AnkiKit
import AnkiSync

struct LoginSheet: View {
    @Environment(\.palette) private var palette

    @Binding var isPresented: Bool
    let onSuccess: () -> Void

    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("Username"), text: $username)
                        .textContentType(.username)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    SecureField(L("Password"), text: $password)
                        .textContentType(.password)
                        .onSubmit { isLoading = canSignIn }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(palette.danger)
                    }
                }
            }
            .navigationTitle(L("Sign In"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) {
                        isLoading = false
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isLoading {
                        ProgressView()
                    } else {
                        Button(L("Sign In")) { isLoading = true }
                            .disabled(!canSignIn)
                    }
                }
            }
            .task(id: isLoading) {
                if isLoading { await login() }
            }
        }
    }

}

private extension LoginSheet {
    var canSignIn: Bool { !username.isEmpty && !password.isEmpty }

    func login() async {
        errorMessage = nil
        do {
            _ = try await SyncClient.login(username: username, password: password)
            isPresented = false
            onSuccess()
        } catch let error as SyncError where error == .authFailed {
            errorMessage = L("That did not work. Are the name and the password right?")
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    LoginSheet(isPresented: .constant(true), onSuccess: {})
}
#endif
