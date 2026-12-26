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
                Toggle(L("Read Books Here"), isOn: Binding($showTab))
                if showTab {
                    NavigationLink(L("How Books Look")) { ReaderSettingsView() }
                }
            } footer: {
                Text(L("Puts “Read” into the menu: the books in your cards, and any word in them becomes a card."))
            }

            Section {
                if let dictionarySettings {
                    NavigationLink(L("Dictionaries")) { dictionarySettings.settings() }
                }
                Toggle(L("Tap a Word to Look It Up"), isOn: Binding($tapLookup))
            } footer: {
                Text(L("Works on cards and in books as soon as you have added a dictionary."))
            }

            Section {
                NavigationLink(L("Word of the Day")) { WordSpotlightSettingsView() }
                    .accessibilityIdentifier("settings.wordSpotlight")
            } footer: {
                Text(L("A word from one of your decks on the Home Screen, and once a day as a message if you like."))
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
