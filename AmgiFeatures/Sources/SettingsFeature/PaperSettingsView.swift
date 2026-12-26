//
//  PaperSettingsView.swift
//  SettingsFeature
//

import AppCore
import Handwriting
import SubjectsFeature
import SwiftUI
import Theme
import UIKit

/// How the pencil and the slides behave, for all documents and all cards.
struct PaperSettingsView: View {
    @AppStorage(WritingTools.Keys.allowsFinger) private var fingerOnPages = UIDevice.current.userInterfaceIdiom != .pad
    @AppStorage(ReviewPreferences.Keys.inkAllowsFinger) private var fingerOnCards = false
    @AppStorage(SlideColour.key) private var colour = SlideColour.white

    var body: some View {
        SettingsPage {
            Section {
                Toggle(L("On slides and paper"), isOn: $fingerOnPages)
                    .accessibilityIdentifier("settings.finger")
                Toggle(L("On cards"), isOn: $fingerOnCards)
            } header: {
                Text("Write With a Finger", bundle: .module)
            } footer: {
                Text("Off: only the pencil writes, and a finger moves the page. On: two fingers move it.", bundle: .module)
            }
            Section {
                Picker(L("Slide Colour"), selection: $colour) {
                    ForEach(SlideColour.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Slide Colour", bundle: .module)
            } footer: {
                Text("Only on the screen. The PDFs stay as they are.", bundle: .module)
            }
        }
        .navigationTitle(L("Pencil and Slides"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
