//
//  LanguageSettingsView.swift
//  SettingsFeature
//

import AppCore
import AppShared
import Sharing
import SwiftUI
import Theme

/// Everything for learning a language: reading books, looking up words, and
/// the word of the day. Off by default, and in one place, because the cards
/// work the same without it.
struct LanguageSettingsView: View {
    @Shared(.appStorage(ReaderPreferences.Keys.showTab))
    private var showTab: Bool = false

    @Shared(.appStorage(ReaderPreferences.Keys.tapLookup))
    private var tapLookup: Bool = true

    @Environment(\.dictionarySettings) private var dictionarySettings

    var body: some View {
        SettingsPage {
            Section {
                Toggle(L("Show Reader tab"), isOn: Binding($showTab))
                if showTab {
                    NavigationLink(L("Reader Display")) { ReaderSettingsView() }
                }
            } header: {
                Text(L("Reader"))
            } footer: {
                Text(L("Reads books from your collection and turns words into cards."))
            }

            Section {
                if let dictionarySettings {
                    NavigationLink(L("Dictionaries")) { dictionarySettings.settings() }
                }
                Toggle(L("Tap word to look up"), isOn: Binding($tapLookup))
            } header: {
                Text(L("Dictionary"))
            } footer: {
                Text(L("Works on cards and in the reader once a dictionary is installed."))
            }

            Section {
                NavigationLink(L("Word Spotlight")) { WordSpotlightSettingsView() }
                    .accessibilityIdentifier("settings.wordSpotlight")
            } footer: {
                Text(L("Shows words from a deck in a widget and in a daily notification."))
            }
        }
        .navigationTitle(L("Language Learning"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
#Preview {
    NavigationStack { LanguageSettingsView() }
}
#endif
