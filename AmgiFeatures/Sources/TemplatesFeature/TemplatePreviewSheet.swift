import SwiftUI
import AppShared
import Theme
import UI
import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies

/// Shows a template that is not saved yet, filled with the fields of a note.
struct TemplatePreviewSheet: View {
    @Dependency(\.cardRenderingService) private var cardRenderingService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.cardPreview) private var cardPreview

    let notetype: Notetype
    let templateIndex: Int
    let loadSampleFields: () async throws -> [String]

    @State private var showsBack = false
    @State private var card: RenderedCard?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
                .navigationTitle(L("Preview"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker(L("Side"), selection: $showsBack) {
                            Text("Front", bundle: .module).tag(false)
                            Text("Back", bundle: .module).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) { dismiss() }
                    }
                }
                .task { await render() }
        }
        .presentationSizing(.page)
    }

    @ViewBuilder
    private var content: some View {
        if let errorMessage {
            ContentUnavailableView(
                L("Template issue"),
                systemImage: "exclamationmark.triangle",
                description: Text(errorMessage)
            )
        } else if let card {
            let html = showsBack ? card.backHTML : card.frontHTML
            if html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView(
                    L("This card has no content to preview."),
                    systemImage: "rectangle.slash"
                )
            } else {
                // The engine answers with the saved CSS, not with the edited one.
                cardPreview?.card(
                    html: html, css: notetype.config.css,
                    isAnswerSide: showsBack, ordinal: UInt32(clamping: templateIndex)
                )
            }
        } else {
            ProgressView()
        }
    }

    private func render() async {
        do {
            let fields = try await loadSampleFields()
            let service = cardRenderingService
            card = try await Task.detached(priority: .userInitiated) { [notetype, templateIndex] in
                try service.renderUncommittedCard(notetype, templateIndex, fields)
            }.value
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
