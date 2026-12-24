//
//  CardRenderingSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 20.07.2026.
//

import SwiftUI
import AmgiCardWeb
import Theme
import AppCore
import Sharing
import ReviewCore
// MemberImportVisibility: CardRenderEngine is ReviewCore's, but its
// `displayName`/`summary` display helpers are ReviewFeature extensions.
import ReviewFeature

/// Which engine draws the cards, for all templates and for single ones.
struct CardRenderingSettingsView: View {
    @Shared(.appStorage(ReviewPreferences.Keys.cardRenderEngine))
    private var engineRaw: String = CardRenderEngine.auto.rawValue

    @Shared(.appStorage(ReviewPreferences.Keys.templateRenderOverrides))
    private var overridesRaw: String = "{}"

    var body: some View {
        SettingsPage {
            Section {
                Picker(L("Engine"), selection: engineBinding) {
                    ForEach(CardRenderEngine.allCases, id: \.self) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
            } footer: {
                Text(selectedEngine.summary)
            }

            Section {
                NavigationLink {
                    TemplateOverridesView()
                } label: {
                    LabeledContent(L("Per-template overrides"), value: L("\(overrideCount) set"))
                }
            } footer: {
                Text(L("Overrides pick an engine for every card of one template and beat the global choice. Stored on this device only."))
            }
        }
        .navigationTitle(L("Card Rendering"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var selectedEngine: CardRenderEngine {
        CardRenderEngine(rawValue: engineRaw) ?? .auto
    }

    private var overrideCount: Int {
        TemplateRenderOverrides.entries(in: overridesRaw).count
    }

    private var engineBinding: Binding<CardRenderEngine> {
        Binding(
            get: { selectedEngine },
            set: { newValue in $engineRaw.withLock { $0 = newValue.rawValue } }
        )
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        CardRenderingSettingsView()
    }
}
#endif
