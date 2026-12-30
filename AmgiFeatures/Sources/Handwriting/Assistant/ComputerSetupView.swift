//
//  ComputerSetupView.swift
//  Handwriting
//

package import SwiftUI
import Theme
import UI

/// Connects the AI programs on my own computer, or lets go of them.
package struct ComputerSetupView: View {
    @State private var link = ComputerLink.saved
    @State private var programs: [ComputerAssistant.Program] = []
    @AppStorage(ComputerAssistant.Program.key) private var first = ComputerAssistant.Program.claude.rawValue
    @State private var pasted = ""
    @State private var pastedIsWrong = false
    @State private var confirmsRemoval = false
    @Bindable private var inbox = ComputerLinkInbox.shared
    @Environment(\.palette) private var palette

    /// Somebody waits for an answer: the way there is on this page too.
    private let isAsked: Bool

    package init(isAsked: Bool = false) { self.isAsked = isAsked }

    package var body: some View {
        Form {
            aboutSection
            if let link {
                readySection(link)
                if isAsked { GoOnButton() }
            } else {
                connectSection
            }
        }
        .groupedPage()
        .navigationTitle(AssistantKind.computer.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { inbox.isWatched = true }
        .onDisappear { inbox.isWatched = false }
        .sheet(item: $inbox.link, onDismiss: { link = ComputerLink.saved }) { ComputerLinkSheet(link: $0) }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent(L("Who Answers"), value: L("Claude, ChatGPT or Gemini"))
            LabeledContent(L("Price"), value: L("The plans you already have there"))
            LabeledContent(L("Needs"), value: L("Your computer, switched on"))
        } footer: {
            Text(L("Only the piece you mark and your question are sent, locked with a key that only this iPad and your computer have. They get nothing else from your computer."))
        }
        .groupedRows()
    }

    private var connectSection: some View {
        Section {
            step(1, L("Start the Amgi helper on your computer."))
            step(2, L("Let it show its code."))
            step(3, L("Scan the code with the Camera app of this iPad, and open the link."))
            TextField(L("Or paste the link here"), text: $pasted)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(connect)
                .accessibilityIdentifier("computer.link")
            Button(L("Connect"), action: connect)
                .disabled(pasted.allSatisfy(\.isWhitespace))
                .accessibilityIdentifier("computer.connect")
        } header: {
            Text(L("Connect It"))
        } footer: {
            if pastedIsWrong {
                Text(L("This is not a link of the helper. It starts with amgi://computer.")).foregroundStyle(palette.danger)
            } else {
                Text(L("When the iPad asks, allow Amgi to find devices in your network."))
            }
        }
        .groupedRows()
    }

    private func step(_ number: Int, _ words: String) -> some View {
        Label { Text(words) } icon: { Image(systemName: "\(number).circle").foregroundStyle(palette.accent) }
    }

    private func readySection(_ link: ComputerLink) -> some View {
        Section {
            LabeledContent(L("Computer"), value: link.host)
            AssistantCheckRow(kind: .computer)
            if programs.count > 1 {
                Picker(L("Ask First"), selection: $first) {
                    ForEach(programs) { Text($0.name).tag($0.rawValue) }
                }
                .accessibilityIdentifier("computer.first")
            }
            Button(L("Disconnect…"), role: .destructive) { confirmsRemoval = true }
                .confirmationDialog(L("Disconnect your computer?"), isPresented: $confirmsRemoval, titleVisibility: .visible) {
                    Button(L("Disconnect"), role: .destructive) {
                        ComputerLink.save(nil)
                        self.link = nil
                    }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text(L("You can scan its code again at any time."))
                }
        } header: {
            Text(L("Connected"))
        } footer: {
            if programs.count > 1 { Text(L("When nothing is left there, the next one answers.")) }
        }
        .groupedRows()
        .task(id: link) { programs = (try? await ComputerAssistant(link: link).programs()) ?? [] }
    }

    private func connect() {
        guard let url = URL(string: pasted.trimmingCharacters(in: .whitespacesAndNewlines)), let new = ComputerLink(url: url), ComputerLink.save(new) else {
            pastedIsWrong = true
            return
        }
        pastedIsWrong = false
        pasted = ""
        link = new
    }
}

/// From setting up a helper to the answer that somebody wanted.
struct GoOnButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Section {
            Button { dismiss() } label: { Text(L("Go On to the Answer")).frame(maxWidth: .infinity) }
                .buttonStyle(.amgiProminent)
                .controlSize(.large)
                .accessibilityIdentifier("assistant.goOn")
                .listRowInsets(EdgeInsets())
        }
        .listRowBackground(Color.clear)
    }
}

/// Asks whether somebody is there, and says what is wrong if not.
struct AssistantCheckRow: View {
    private enum Check: Equatable { case none, running, good, bad(String, String?) }

    let kind: AssistantKind
    var onGood: () -> Void = {}

    @State private var check = Check.none
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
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
                .contentShape(.rect)
            }
            .disabled(check == .running)
            .accessibilityIdentifier("assistant.try")
            if case .bad(let problem, let details) = check {
                Text(problem)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.danger)
                if let details { RefusalDetails(details) }
            }
        }
        .task { await tryIt() }
    }

    private func tryIt() async {
        check = .running
        do {
            try await kind.assistant().tryOut()
            check = .good
            onGood()
        } catch is CancellationError {
            check = .none
        } catch {
            check = .bad(error.localizedDescription, (error as? ServiceRefusal)?.details)
        }
    }
}

/// What a service said, word for word. It can be copied.
package struct RefusalDetails: View {
    private let words: String
    @Environment(\.palette) private var palette

    package init(_ words: String) { self.words = words }

    package var body: some View {
        Text(verbatim: words)
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityIdentifier("service.details")
    }
}

/// Somebody opened the link of a helper. Any page could hold such a link, so
/// nothing happens before a yes.
package struct ComputerLinkSheet: View {
    let link: ComputerLink

    @State private var isConnected = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    package init(link: ComputerLink) { self.link = link }

    package var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(L("Computer"), value: link.host)
                    if isConnected {
                        AssistantCheckRow(kind: .computer)
                    } else {
                        Button(L("Connect")) { isConnected = ComputerLink.save(link) }
                            .accessibilityIdentifier("computer.connect")
                    }
                } footer: {
                    Text(isConnected
                        ? L("Take the AI Pen and circle anything on a page.")
                        : L("Connect only if you scanned the code on your own screen. The pieces you ask about are then sent to this computer."))
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Connect to Your Computer?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: isConnected ? .confirmationAction : .cancellationAction) {
                    Button(isConnected ? L("Done") : L("Cancel")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
