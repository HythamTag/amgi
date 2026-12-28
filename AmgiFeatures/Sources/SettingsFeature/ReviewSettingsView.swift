//
//  ReviewSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import SwiftUI
import AppCore
import Theme
import Sharing
import ReviewCore
import ReviewFeature
import SubjectsFeature

struct ReviewSettingsView: View {
    let store: FolderStore

    @Shared(.appStorage(ReviewPreferences.Keys.cardContentAlignment))
    private var cardContentAlignment: String = CardWebViewContentAlignment.center.rawValue

    @Shared(.appStorage(ReviewPreferences.Keys.showRemainingDays))
    private var showRemainingDays: Bool = true

    @Shared(.appStorage(ReviewPreferences.Keys.showNextReviewTime))
    private var showNextReviewTime: Bool = true

    @Shared(.appStorage(ReviewPreferences.Keys.simpleCardStyle))
    private var simpleCardStyle: Bool = true

    @Shared(.appStorage(ReviewPreferences.Keys.breakAfter))
    private var breakAfter = ReviewPreferences.breakAfter

    @Shared(.appStorage(ReviewPreferences.Keys.playAudioInSilentMode))
    private var playAudioInSilentMode: Bool = false

    var body: some View {
        SettingsPage {
            ReminderSections(store: store)
            breakSection
            cardDisplaySection
            answerButtonsSection
            audioSection
        }
        .navigationTitle(L("Studying"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var cardDisplaySection: some View {
        Section {
            Toggle(L("Simple cards in the look of the app"), isOn: Binding($simpleCardStyle))
            Picker(L("Where the words stand"), selection: Binding($cardContentAlignment)) {
                Text("In the middle", bundle: .module).tag(CardWebViewContentAlignment.center.rawValue)
                Text("At the top", bundle: .module).tag(CardWebViewContentAlignment.top.rawValue)
            }
            NavigationLink(value: SettingsCategory.templates) { Text("Card Templates", bundle: .module) }
                .accessibilityIdentifier("settings.templates")
        } header: {
            Text(L("Cards"))
        } footer: {
            Text(L("For cards with words only. Turn this off to see every card exactly as its template describes it."))
        }
    }

    private var answerButtonsSection: some View {
        Section {
            Toggle(L("How many cards are left"), isOn: Binding($showRemainingDays))
            Toggle(L("When the card comes back"), isOn: Binding($showNextReviewTime))
        } header: {
            Text(L("Show Me"))
        }
    }

    private var breakSection: some View {
        Section {
            Picker(L("Offer a break"), selection: Binding($breakAfter)) {
                Text("Never", bundle: .module).tag(0)
                ForEach([25, 45, 60, 90], id: \.self) { minutes in
                    Text("After \(minutes) minutes", bundle: .module).tag(minutes)
                }
            }
            .accessibilityIdentifier("settings.break")
        } header: {
            Text("Breaks", bundle: .module)
        } footer: {
            Text("It comes between two cards, never while you answer.", bundle: .module)
        }
    }

    private var audioSection: some View {
        Section {
            Toggle(L("Play audio in silent mode"), isOn: Binding($playAudioInSilentMode))
        } header: {
            Text(L("Audio"))
        }
    }
}

#if DEBUG

#Preview {
    NavigationStack {
        ReviewSettingsView(store: FolderStore())
    }
}
#endif
