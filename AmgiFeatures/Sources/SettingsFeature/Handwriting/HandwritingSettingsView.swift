//
//  HandwritingSettingsView.swift
//  SettingsFeature
//

import AppCore
import Handwriting
import Sharing
import SubjectsFeature
import SwiftUI
import Theme
import UIKit

/// Everything about the pencil: who writes, and how handwriting becomes type.
struct HandwritingSettingsView: View {
    @AppStorage(WritingTools.Keys.allowsFinger) private var fingerOnPages = UIDevice.current.userInterfaceIdiom != .pad
    @AppStorage(ReviewPreferences.Keys.inkAllowsFinger) private var fingerOnCards = false
    @AppStorage(WritingTools.Keys.crossesOut) private var crossesOut = true
    @AppStorage(WritingTools.Keys.cleansShapes) private var cleansShapes = true
    @AppStorage(WritingTools.Keys.tapsUndo) private var tapsUndo = true
    @AppStorage(PencilTap.key) private var pencilTap = PencilTap.standard
    @AppStorage(BoxCare.key) private var boxCare = BoxCare.normal
    @Shared(.appStorage(ReaderSettings.Keys.place)) private var place = ReaderSettings.Place.automatic
    @Shared(.appStorage(ReaderSettings.Keys.model)) private var model = FormulaModel.standard
    @Shared(.appStorage(ReaderSettings.Keys.languages)) private var languages = ReaderSettings.Languages.english
    @Shared(.appStorage(ReaderSettings.Keys.marksUnsure)) private var marksUnsure = true
    @Shared(.appStorage(ReaderSettings.Keys.whileWriting)) private var whileWriting = false
    @Shared(.appStorage(ReaderSettings.Keys.letters)) private var letters = Letters.friendly
    @AppStorage(ReaderSettings.Keys.preview) private var hasPreview = true
    @Shared(.appStorage(ReaderSettings.Keys.wait)) private var wait = ReaderSettings.standardWait
    @State private var ready: Set<ReaderSettings.Place> = []
    @State private var correctionCount = 0

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            fingerSection
            penSection
            tapSection
            boxSection
            whileWritingSection
            resultSection
            readerSection
            wordsSection
            sidePageSection
        }
        .navigationTitle(L("Writing"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ready = Set(ReaderSettings.Place.allCases.filter(\.isSetUp))
            correctionCount = LearnedStore.shared.signs.fixes.reduce(0) { $0 + $1.times }
        }
    }

    private var fingerSection: some View {
        Section {
            Toggle(L("On slides and paper"), isOn: $fingerOnPages)
                .accessibilityIdentifier("settings.finger")
            Toggle(L("On cards"), isOn: $fingerOnCards)
        } header: {
            Text("Write With a Finger", bundle: .module)
        } footer: {
            Text("Off: only the pencil writes, and a finger moves the page. On: two fingers move it.", bundle: .module)
        }
    }

    private var penSection: some View {
        Section {
            Toggle(L("Scribble over something to delete it"), isOn: $crossesOut)
                .accessibilityIdentifier("settings.crossesOut")
            Toggle(L("Hold the pen still for a clean shape"), isOn: $cleansShapes)
                .accessibilityIdentifier("settings.cleansShapes")
        } header: {
            Text("With the Pen", bundle: .module)
        } footer: {
            Text("Everywhere you write. Undo takes it back.", bundle: .module)
        }
    }

    private var tapSection: some View {
        Section {
            Toggle(L("Tap with two fingers to undo"), isOn: $tapsUndo)
                .accessibilityIdentifier("settings.tapsUndo")
            Picker(L("Double tap on the pencil"), selection: $pencilTap) {
                Text("Undo", bundle: .module).tag(PencilTap.undo)
                Text("Eraser", bundle: .module).tag(PencilTap.eraser)
            }
            .accessibilityIdentifier("settings.pencilTap")
        } footer: {
            Text("Three fingers bring it back.", bundle: .module)
        }
    }

    private var boxSection: some View {
        Section {
            Picker(L("Drawing a box"), selection: $boxCare) {
                Text("Easy", bundle: .module).tag(BoxCare.easy)
                Text("Normal", bundle: .module).tag(BoxCare.normal)
                Text("Careful", bundle: .module).tag(BoxCare.careful)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("settings.boxCare")
            BoxTryField(care: boxCare)
        } header: {
            Text("Boxes on a Map", bundle: .module)
        } footer: {
            Text(boxAdvice)
        }
    }

    private var boxAdvice: String {
        switch boxCare {
        case .easy: L("Crooked lines and small gaps are fine. Try it here.")
        case .normal: L("A box has to look like one. Try it here.")
        case .careful: L("Only when you hold the pen still at the end. Try it here.")
        }
    }

    private var sidePageSection: some View {
        Section {
            NavigationLink { SidePageSettingsView() } label: { Text("Side Pages", bundle: .module) }
                .accessibilityIdentifier("settings.sidePages")
        } footer: {
            Text("Notes, derivations, examples: paper of its own beside a slide or in a box.", bundle: .module)
        }
    }

    private var readerSection: some View {
        Section {
            Picker(L("Reader"), selection: Binding($place)) {
                ForEach(ReaderSettings.Place.allCases) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("handwriting.place")
            // Set up in one place only.
            NavigationLink { AssistantSettingsList() } label: {
                LabeledContent(L("My Computer and Gemini"), value: isHelped ? L("Ready") : L("Not set up"))
            }
            .accessibilityIdentifier("handwriting.helpers")
            link(.online) { OnlineReaderView() }
            NavigationLink { DeviceReaderView() } label: { LabeledContent(L("Reader on This iPad"), value: model.name) }
                .accessibilityIdentifier("handwriting.device")
        } header: {
            Text(L("Who Reads My Formulas"))
        } footer: {
            Text(advice)
        }
    }

    private var isHelped: Bool { ready.contains(.computer) || ready.contains(.gemini) }

    private var advice: String {
        switch place {
        case .automatic where place.helpers(beside: model).isEmpty:
            L("This iPad reads them. Set up your computer or Gemini, and fewer signs will be wrong. Without internet, this iPad always helps out.")
        case .automatic: L("The best one that can be reached reads them: first your computer, then Gemini. Without internet it is this iPad.")
        case .device: L("Your formulas never leave this iPad. Claude on your computer makes fewer mistakes with them.")
        case .online where model.isBetterThanOnline: L("This iPad makes fewer mistakes than the online reader. Automatic is the better choice.")
        case _ where !ready.contains(place): L("Until you set it up, this iPad reads your formulas.")
        default: L("When it can't be reached, this iPad reads your formulas.")
        }
    }

    private func link(_ place: ReaderSettings.Place, @ViewBuilder to page: @escaping () -> some View) -> some View {
        NavigationLink(destination: page) {
            LabeledContent(place.label, value: ready.contains(place) ? L("Ready") : L("Not set up"))
        }
        .accessibilityIdentifier("handwriting.\(place.rawValue)")
    }

    private var wordsSection: some View {
        Section {
            Picker(L("My Words"), selection: Binding($languages)) {
                ForEach(ReaderSettings.Languages.allCases) { Text($0.label).tag($0) }
            }
        } footer: {
            Text(L("Words are always read on this iPad."))
        }
    }

    private var whileWritingSection: some View {
        Section {
            Toggle(L("Turn into type while I write"), isOn: Binding($whileWriting))
                .accessibilityIdentifier("handwriting.whileWriting")
            Toggle(L("Show equations before they change"), isOn: $hasPreview)
                .accessibilityIdentifier("handwriting.preview")
            Picker(L("When my pen rests for"), selection: Binding($wait)) {
                ForEach(ReaderSettings.waits, id: \.self) { Text(L("\(Int($0)) seconds")).tag($0) }
            }
            .accessibilityIdentifier("handwriting.wait")
        } header: {
            Text("Turn Into Type", bundle: .module)
        } footer: {
            Text(L("Nothing changes while you write: every new line starts the wait again. Below an equation you see how it is read: tap a wrong sign to change it. Writing that is not clear stays as it is. This also counts for maps, cards and questions."))
        }
    }

    private var resultSection: some View {
        Section {
            NavigationLink { LettersSettingsView() } label: {
                LabeledContent(L("Letters")) { Text(letters.label).font(letters.label(size: 17)) }
            }
            Toggle(L("Mark signs that are not clear"), isOn: Binding($marksUnsure))
            NavigationLink { LearnedWritingView() } label: {
                LabeledContent(L("It Learns My Writing"), value: L("\(correctionCount) corrections"))
            }
            .accessibilityIdentifier("handwriting.learned")
        } header: {
            Text(L("The Result"))
        } footer: {
            Text(L("Tap a marked sign to choose the right one. Your handwriting is always kept: hold the typed words and choose Back to My Writing."))
        }
    }
}

/// The letters for words that were turned into type.
private struct LettersSettingsView: View {
    @Shared(.appStorage(ReaderSettings.Keys.letters)) private var chosen = Letters.friendly
    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            section(L("Like Handwriting"), Letters.handwritten)
            section(L("Clear"), Letters.clear)
        }
        .navigationTitle(L("Letters"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, _ all: [Letters]) -> some View {
        Section {
            ForEach(all) { letters in
                Button { $chosen.withLock { $0 = letters } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                            Text(letters.label)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                            Text("The gradient shows the way up", bundle: .module)
                                .font(letters.label(size: 24))
                                .foregroundStyle(palette.textPrimary)
                        }
                        Spacer()
                        if chosen == letters {
                            Image(systemName: "checkmark")
                                .foregroundStyle(palette.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen == letters ? .isSelected : [])
            }
        } header: {
            Text(title)
        }
    }
}
