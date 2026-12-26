import AppCore
import Foundation
package import SwiftUI
import Theme
#if canImport(UIKit)
import UIKit
#endif
import AppShared
import AnkiKit

package struct WordSpotlightSettingsView: View {
    package init() {}

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = WordSpotlightSettingsModel()

    package var body: some View {
        Form {
            currentWordSection
            errorSection
            sourceSection
            rotationSection
            notificationsSection

            if model.isSaving {
                Section { ProgressView(L("Saving…")) }
            }
            if model.savedPreferences.isConfigured {
                Section {
                    Button(L("Turn Off the Word of the Day"), role: .destructive) {
                        Task { await model.disable() }
                    }
                }
            }
            Section {
                Text("Home Screen: touch and hold → Edit → Add Widget → Amgi → Word of the Day.", bundle: .module)
                Text("Lock Screen: touch and hold → Customize → Lock Screen → Add Widgets → Amgi.", bundle: .module)
            }
            .foregroundStyle(palette.textSecondary)
        }
        .disabled(model.isLoading || model.isSaving || model.isAdvancing)
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .navigationTitle(L("Word of the Day"))
        .task { await model.load() }
        .task(id: model.preferences.notetypeID) { await model.loadFields() }
        .task(id: "\(model.preferences.sourceID)-\(model.isLoading)") { await model.loadPreview() }
        .onChange(of: model.preferences.sourceID) { _, _ in model.sourceStatus = nil }
        .onChange(of: model.optionValues(model.preferences)) { _, options in
            guard !model.isLoading, !model.isSaving, model.savedPreferences.isConfigured,
                  options != model.optionValues(model.savedPreferences) else { return }
            Task { await model.saveOptions() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.controller.refresh() } }
        }
    }

    @ViewBuilder private var currentWordSection: some View {
        if model.savedPreferences.isConfigured {
            Section(L("The Word Now")) {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if let word = model.controller.schedule?.word(on: context.date) {
                        wordContent(word)
                    } else {
                        Text("No word yet. Choose a deck below.", bundle: .module)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Button {
                    Task { await model.advance() }
                } label: {
                    HStack {
                        Label(L("Next Word"), systemImage: "arrow.forward")
                        Spacer()
                        if model.isAdvancing { ProgressView() }
                    }
                }
                .disabled(!model.controller.canAdvance || model.isAdvancing)
                if model.controller.wordCount == 1 {
                    Text("There is only one word in this deck.", bundle: .module)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    @ViewBuilder private var errorSection: some View {
        if let error = model.error ?? model.controller.error {
            Section {
                Text(error).foregroundStyle(palette.danger)
                Button(L("Try Again")) { Task { await model.retry() } }
            }
        }
    }

    private var sourceSection: some View {
        Section {
            Picker(L("Deck"), selection: $model.preferences.deckID) {
                Text("Choose a deck", bundle: .module).tag(Int64(0))
                ForEach(model.decks) { Text($0.name).tag($0.id.rawValue) }
            }
            .accessibilityIdentifier("wordSpotlight.deck")
            Picker(L("Kind of Card"), selection: $model.preferences.notetypeID) {
                Text("Choose a kind", bundle: .module).tag(Int64(0))
                ForEach(model.notetypes) { Text($0.name).tag($0.id.rawValue) }
            }
            fieldPicker(L("Word"), selection: $model.preferences.termField)
            fieldPicker(L("Meaning"), selection: $model.preferences.meaningField)
            fieldPicker(L("How to Say It (if you like)"), selection: $model.preferences.readingField)

            if model.needsSourceSave { sourcePreview }

            Button(model.savedPreferences.isConfigured ? L("Use These Words") : L("Turn On the Word of the Day")) {
                Task { await model.saveSource() }
            }
            .disabled(!model.canSaveSource)
            .accessibilityIdentifier("wordSpotlight.saveSource")
            if let sourceStatus = model.sourceStatus, !model.needsSourceSave {
                Text(sourceStatus).foregroundStyle(palette.textSecondary)
            }
        } header: {
            Text("Where the Words Come From", bundle: .module)
        } footer: {
            Text("Takes up to 500 cards. Looking at a word does not count as an answer.", bundle: .module)
        }
    }

    @ViewBuilder private var sourcePreview: some View {
        switch model.preview {
        case .loading:
            ProgressView(L("Looking for words…"))
        case .ready(_, let words) where !words.isEmpty:
            if let word = words.first { wordContent(word) }
            Text("\(words.count) words. Do the word and its meaning look right?", bundle: .module)
                .amgiFont(.caption).foregroundStyle(palette.textSecondary)
        case .failed(let message):
            Text(message).foregroundStyle(palette.danger)
            Button(L("Try Again")) { Task { await model.loadPreview() } }
        case .idle, .ready:
            Text(model.preferences.isConfigured
                 ? "No words found. Choose other fields or another deck."
                 : "Choose a deck and a kind of card, and you see a word here.", bundle: .module)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var rotationSection: some View {
        Section {
            Picker(L("A New Word"), selection: Binding(
                get: { model.preferences.rotationHours }, set: { model.preferences.intervalHours = $0 }
            )) {
                Text("Every day", bundle: .module).tag(24)
                Text("Every hour", bundle: .module).tag(1)
                Text("Every 3 hours", bundle: .module).tag(3)
                Text("Every 6 hours", bundle: .module).tag(6)
                Text("Every 12 hours", bundle: .module).tag(12)
            }
        } footer: {
            Text("The Home Screen may show the new word a little later.", bundle: .module)
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle(L("Daily Message"), isOn: $model.preferences.notifications)
            if model.preferences.notifications {
                DatePicker(L("Time"), selection: notificationTime, displayedComponents: .hourAndMinute)
                Toggle(L("Show the Word in It"), isOn: $model.preferences.showWord)
            }
            if model.controller.notificationsDenied {
                Text("Messages from Amgi are turned off in the Settings app.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
                #if canImport(UIKit)
                Button(L("Open These Settings")) {
                    guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                #endif
            }
        } footer: {
            Text("Comes without a sound. Open Amgi every two weeks at least, so that it has new words.", bundle: .module)
        }
    }

    private func wordContent(_ word: SpotlightWord) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(word.term).amgiFont(.sectionHeading)
            if !word.reading.isEmpty { Text(word.reading).foregroundStyle(palette.textSecondary) }
            Text(word.meaning)
        }
        .textSelection(.enabled)
    }

    private func fieldPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("None", bundle: .module).tag("")
            ForEach(model.fields, id: \.self) { Text($0).tag($0) }
        }
        .disabled(model.fields.isEmpty)
    }

    private var notificationTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: model.preferences.hour, minute: model.preferences.minute, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            model.preferences.hour = parts.hour ?? 9
            model.preferences.minute = parts.minute ?? 0
        }
    }
}
