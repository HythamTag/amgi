//
//  ServiceSetupView.swift
//  Handwriting
//

package import SwiftUI
import Theme
import UI

/// The key of a service on the internet, and what happens with a question
/// there.
package struct ServiceSetupView: View {
    private let kind: AssistantKind
    private let isAsked: Bool

    @State private var link: ServiceLink
    @State private var isSetUp: Bool
    @State private var problem: String?
    @State private var left: Int?
    @State private var confirmsRemoval = false
    /// What the service says that it has.
    @State private var models: [String] = []
    /// Everything that is saved is tried at once.
    @State private var saves = 0
    @Environment(\.palette) private var palette

    /// - Parameter isAsked: somebody waits for an answer.
    package init(_ kind: AssistantKind, isAsked: Bool = false) {
        self.kind = kind
        self.isAsked = isAsked
        let saved = ServiceLink.saved(kind)
        _link = State(initialValue: saved ?? ServiceLink(kind))
        _isSetUp = State(initialValue: saved != nil)
    }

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
        .navigationTitle(kind.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: What it is

    private var aboutSection: some View {
        Section {
            switch kind {
            case .groq:
                LabeledContent(L("Who Answers"), value: "Qwen")
                LabeledContent(L("Price"), value: L("Free, with a limit for each day"))
            case .openRouter:
                LabeledContent(L("Who Answers"), value: L("A free model that can see pictures"))
                LabeledContent(L("Price"), value: L("Free, about 50 questions each day"))
            case .nvidia:
                LabeledContent(L("Who Answers"), value: L("A free model that can see pictures"))
                LabeledContent(L("Price"), value: L("Free for trying it out"))
            default:
                LabeledContent(L("Who Answers"), value: L("Any service that talks like ChatGPT’s"))
            }
        } footer: {
            Text(about)
        }
        .groupedRows()
    }

    private var about: String {
        let sent = L("Only the piece you mark and your question are sent.")
        return switch kind {
        case .groq: sent + " " + L("Groq promises not to learn from them. It is in the USA.")
        case .openRouter: sent + " " + L("OpenRouter gives them to another company each time.")
        case .nvidia: sent + " " + L("NVIDIA may learn from them. It is in the USA.")
        default: L("For example a model on a computer at home, or a service that you pay. The piece you mark and your question go to its address.")
        }
    }

    private var keyPage: URL? {
        switch kind {
        case .groq: URL(string: "https://console.groq.com/keys")
        case .openRouter: URL(string: "https://openrouter.ai/settings/keys")
        case .nvidia: URL(string: "https://build.nvidia.com/settings/api-keys")
        default: nil
        }
    }

    // MARK: Setting it up

    private var keySection: some View {
        Section {
            if let keyPage {
                Link(destination: keyPage) { Label(L("Get a Free Key"), systemImage: "safari") }
            } else {
                typed(L("Address"), $link.address).keyboardType(.URL).accessibilityIdentifier("service.address")
                typed(L("Model"), $link.model).accessibilityIdentifier("service.model")
            }
            SecureField(kind == .own ? L("Key, if it has one") : L("Paste the key here"), text: $link.key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("service.key")
            Button(L("Save"), action: save)
                .disabled(kind == .own ? isBlank(link.address) || isBlank(link.model) : isBlank(link.key))
                .accessibilityIdentifier("service.save")
        } header: {
            Text(L("Set It Up"))
        } footer: {
            if let problem {
                Text(problem).foregroundStyle(palette.danger)
            } else {
                Text(kind == .own
                    ? L("The address often ends with /v1. The key stays in the keychain of this iPad.")
                    : L("Sign in on that page and copy the key. It stays in the keychain of this iPad."))
            }
        }
        .groupedRows()
    }

    private func typed(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    private func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    private func save() {
        guard let address = ServiceLink.tidied(link.address) else {
            problem = L("This address can't be used. It starts with https://, or with http:// when it is in your own Wi-Fi.")
            return
        }
        link.address = address
        link.model = ServiceLink.tidiedModel(link.model)
        link.key = link.key.trimmingCharacters(in: .whitespacesAndNewlines)
        isSetUp = ServiceLink.save(link, for: place)
        saves += 1
        problem = isSetUp ? nil : L("The key could not be saved. Try it once more.")
    }

    // MARK: Ready

    /// NVIDIA has a place of its own, also when someone types its address.
    private var place: AssistantKind { kind == .own && link.isNVIDIA ? .nvidia : kind }

    private var modelRow: some View {
        LabeledContent(L("Model")) {
            typed(L("Model"), $link.model)
                .multilineTextAlignment(.trailing)
                .submitLabel(.done)
                .onSubmit(save)
        }
    }

    /// Nobody has to type a name that has to be right to the letter.
    private var modelMenu: some View {
        Menu(L("Choose From Its List")) {
            ForEach(models, id: \.self) { name in
                Button {
                    link.model = name
                    save()
                } label: {
                    if name == link.model { Label(name, systemImage: "checkmark") } else { Text(verbatim: name) }
                }
            }
        }
        .accessibilityIdentifier("service.models")
    }

    private func loadModels() async {
        if place == .nvidia {
            models = ServiceLink.nvidiaModels
        } else if place == .own {
            models = (try? await ServiceAssistant(kind: place, link: link).models()) ?? []
        }
    }

    private var readySection: some View {
        Section {
            AssistantCheckRow(kind: place) {
                // Another model may have answered.
                if let new = ServiceLink.saved(place) { link = new }
            }
            .id(saves)
            if let left { LabeledContent(L("Left Today"), value: "\(left)") }
            if kind == .openRouter {
                Toggle(L("Only models that keep nothing"), isOn: $link.keepsNothing)
                    .accessibilityIdentifier("service.keepsNothing")
            }
            // Services change their models now and then.
            modelRow
            if !models.isEmpty { modelMenu }
            Button(L("Remove the Key…"), role: .destructive) { confirmsRemoval = true }
                .confirmationDialog(L("Remove the key?"), isPresented: $confirmsRemoval, titleVisibility: .visible) {
                    Button(L("Remove"), role: .destructive) {
                        ServiceLink.save(nil, for: place)
                        link = ServiceLink(kind)
                        isSetUp = false
                    }
                    Button(L("Cancel"), role: .cancel) {}
                }
        } header: {
            Text(L("Ready"))
        } footer: {
            if kind == .openRouter {
                Text(link.keepsNothing
                    ? L("When no free model follows this rule, the next one of your list answers.")
                    : L("Some of the free models may keep your questions and learn from them."))
            }
        }
        .groupedRows()
        .onChange(of: link.keepsNothing) { save() }
        .task { left = await ServiceAssistant(kind: kind, link: link).left() }
        .task { await loadModels() }
    }
}
