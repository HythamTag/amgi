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

struct ReviewSettingsView: View {
    @Shared(.appStorage(ReviewPreferences.Keys.openLinksExternally))
    private var openLinksExternally: Bool = true

    @Shared(.appStorage(ReviewPreferences.Keys.cardContentAlignment))
    private var cardContentAlignment: String = CardWebViewContentAlignment.center.rawValue

    @Shared(.appStorage(ReviewPreferences.Keys.autoMatchCardBackground))
    private var autoMatchCardBackground: Bool = true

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
            cardDisplaySection
            answerButtonsSection
            breakSection
            audioSection
        }
        .navigationTitle(L("While I Study"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var cardDisplaySection: some View {
        Section {
            Toggle(L("Show simple cards in the app's style"), isOn: Binding($simpleCardStyle))
            Toggle(L("Match toolbar to card background"), isOn: Binding($autoMatchCardBackground))
            Toggle(L("Open links externally"), isOn: Binding($openLinksExternally))
            Picker(L("Content alignment"), selection: Binding($cardContentAlignment)) {
                Text("Center", bundle: .module).tag(CardWebViewContentAlignment.center.rawValue)
                Text("Top", bundle: .module).tag(CardWebViewContentAlignment.top.rawValue)
            }
        } header: {
            Text(L("Card Display"))
        } footer: {
            Text(L("Cards with plain text only are drawn by the app. Turn this off to see every card exactly as its template describes it. Cards you write on always use their template."))
        }
    }

    private var answerButtonsSection: some View {
        Section {
            Toggle(L("Show remaining counts"), isOn: Binding($showRemainingDays))
            Toggle(L("Show next review time"), isOn: Binding($showNextReviewTime))
        } header: {
            Text(L("Answer Buttons"))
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
        ReviewSettingsView()
    }
}
#endif
