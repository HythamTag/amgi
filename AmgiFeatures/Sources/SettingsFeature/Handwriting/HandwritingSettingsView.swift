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

/// The pencil: who writes, how handwriting becomes type, and who reads the
/// formulas. What hardly anybody changes lies behind "More".
struct HandwritingSettingsView: View {
    @AppStorage(WritingTools.Keys.allowsFinger) private var fingerOnPages = UIDevice.current.userInterfaceIdiom != .pad
    @Shared(.appStorage(ReaderSettings.Keys.place)) private var place = ReaderSettings.Place.device
    @Shared(.appStorage(ReaderSettings.Keys.whileWriting)) private var whileWriting = false
    @Shared(.appStorage(ReaderSettings.Keys.letters)) private var letters = Letters.friendly
    @Shared(.appStorage(ReaderSettings.Keys.wait)) private var wait = ReaderSettings.standardWait

    var body: some View {
        SettingsPage {
            fingerSection
            typeSection
            readerSection
            moreSection
        }
        .navigationTitle(L("Writing"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var fingerSection: some View {
        Section {
            Toggle(L("Write with a finger"), isOn: $fingerOnPages)
                .accessibilityIdentifier("settings.finger")
        } footer: {
            Text("Off: only the pencil writes, and a finger moves the page. On: two fingers move it.", bundle: .module)
        }
    }

    private var typeSection: some View {
        Section {
            Toggle(L("Turn into type while I write"), isOn: Binding($whileWriting))
                .accessibilityIdentifier("handwriting.whileWriting")
            Picker(L("When my pen rests for"), selection: Binding($wait)) {
                ForEach(ReaderSettings.waits, id: \.self) { Text(L("\(Int($0)) seconds")).tag($0) }
            }
            .accessibilityIdentifier("handwriting.wait")
            NavigationLink { LettersSettingsView() } label: {
                LabeledContent(L("Font")) { Text(letters.label).font(letters.label(size: 17)) }
            }
            .accessibilityIdentifier("handwriting.font")
        } header: {
            Text("Turn Into Type", bundle: .module)
        } footer: {
            Text(L("Nothing changes while you write: every new line starts the wait again. The wait also counts for maps, cards and questions. Your handwriting is always kept: hold the typed words and choose Back to My Writing."))
        }
    }

    private var readerSection: some View {
        Section {
            NavigationLink { FormulaReadersView() } label: { LabeledContent(L("Who Reads My Formulas"), value: place.label) }
                .accessibilityIdentifier("handwriting.readers")
        }
    }

    private var moreSection: some View {
        Section {
            NavigationLink { MoreWritingSettingsView() } label: { Text("More", bundle: .module) }
                .accessibilityIdentifier("handwriting.more")
        } footer: {
            Text("Scribbles and clean shapes, taps, boxes on a map, signs, Side Pages.", bundle: .module)
        }
    }
}

/// What works well for most people as it is.
struct MoreWritingSettingsView: View {
    @AppStorage(ReviewPreferences.Keys.inkAllowsFinger) private var fingerOnCards = false
    @AppStorage(WritingTools.Keys.crossesOut) private var crossesOut = true
    @AppStorage(WritingTools.Keys.cleansShapes) private var cleansShapes = true
    @AppStorage(WritingTools.Keys.tapsUndo) private var tapsUndo = true
    @AppStorage(PencilTap.key) private var pencilTap = PencilTap.standard
    @AppStorage(BoxCare.key) private var boxCare = BoxCare.normal
    @AppStorage(ReaderSettings.Keys.preview) private var hasPreview = true
    @AppStorage(ReaderSettings.Keys.cardFormulaSuggestions) private var suggestsCardFormulas = true
    @Shared(.appStorage(ReaderSettings.Keys.marksUnsure)) private var marksUnsure = true
    @State private var correctionCount = 0

    var body: some View {
        SettingsPage {
            penSection
            tapSection
            boxSection
            signSection
            cardSection
            sidePageSection
        }
        .navigationTitle(L("More"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { correctionCount = LearnedStore.shared.signs.fixes.reduce(0) { $0 + $1.times } }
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

    private var signSection: some View {
        Section {
            Toggle(L("Show equations before they change"), isOn: $hasPreview)
                .accessibilityIdentifier("handwriting.preview")
            Toggle(L("Suggest formulas from my cards"), isOn: $suggestsCardFormulas)
                .accessibilityIdentifier("handwriting.cardFormulaSuggestions")
            Toggle(L("Mark signs that are not clear"), isOn: Binding($marksUnsure))
            NavigationLink { LearnedWritingView() } label: {
                LabeledContent(L("It Learns My Writing"), value: L("\(correctionCount) corrections"))
            }
            .accessibilityIdentifier("handwriting.learned")
        } header: {
            Text("Equations", bundle: .module)
        } footer: {
            Text(L("Below an equation you see how it is read: tap a wrong or marked sign to choose the right one. Writing that is not clear stays as it is. Card matches can help with uncertain formulas; turn them off to hide those suggestions."))
        }
    }

    private var cardSection: some View {
        Section {
            Toggle(L("Write with a finger on cards"), isOn: $fingerOnCards)
                .accessibilityIdentifier("settings.fingerOnCards")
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
}

/// Who reads the formulas: the computer, Gemini, a reader online or this iPad.
struct FormulaReadersView: View {
    @Shared(.appStorage(ReaderSettings.Keys.place)) private var place = ReaderSettings.Place.device
    @Shared(.appStorage(ReaderSettings.Keys.model)) private var model = FormulaModel.standard
    @Shared(.appStorage(ReaderSettings.Keys.checking)) private var checking = ReaderSettings.Checking.whenUncertain
    @Shared(.appStorage(ReaderSettings.Keys.languages)) private var languages = ReaderSettings.Languages.english
    @State private var ready: Set<ReaderSettings.Place> = []

    var body: some View {
        SettingsPage {
            wordsSection
            readerSection
        }
            .navigationTitle(L("Who Reads My Formulas"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if place == .online { $place.withLock { $0 = .device } }
                ready = Set(ReaderSettings.Place.allCases.filter(\.isSetUp))
            }
    }

    private var wordsSection: some View {
        Section {
            Picker(L("Words"), selection: Binding($languages)) {
                ForEach(ReaderSettings.Languages.allCases) { Text($0.label).tag($0) }
            }
        } footer: {
            Text(L("Words are read on this iPad and are never sent to an online reader."))
        }
    }

    private var readerSection: some View {
        Section {
            Picker(L("Formula reader"), selection: Binding($place)) {
                ForEach(ReaderSettings.Place.choices) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("handwriting.place")
            if place != .device {
                NavigationLink { AssistantSettingsList() } label: {
                    LabeledContent(L("Set up computer and Gemini"), value: isHelped ? L("Ready") : L("Not set up"))
                }
                .accessibilityIdentifier("handwriting.helpers")
                Picker(L("Ask an extra reader"), selection: Binding($checking)) {
                    ForEach(ReaderSettings.Checking.allCases) { Text($0.label).tag($0) }
                }
                .accessibilityIdentifier("handwriting.checking")
            }
            NavigationLink { DeviceReaderView() } label: { LabeledContent(L("Reader on This iPad"), value: model.name) }
                .accessibilityIdentifier("handwriting.device")
        } footer: {
            Text(advice)
        }
    }

    private var isHelped: Bool {
        switch place {
        case .automatic: ready.contains(.computer) || ready.contains(.gemini)
        case .computer: ready.contains(.computer)
        case .gemini: ready.contains(.gemini)
        case .online, .device: false
        }
    }

    private var checkScope: String {
        switch checking {
        case .whenUncertain: L("Only uncertain formula lines")
        case .always: L("Every formula line")
        }
    }

    private var advice: String {
        switch place {
        case .automatic where place.helpers(beside: model).isEmpty:
            L("This iPad reads every formula. Set up your computer or Gemini to check uncertain formulas.")
        case .automatic:
            L("This iPad reads formulas first. \(checkScope) are sent to your computer, then Gemini if needed. If neither is available, the iPad result is kept.")
        case .device:
            L("Words and formulas stay on this iPad. Nothing is sent to an online reader.")
        case .computer where !ready.contains(.computer):
            L("Until your computer is set up, formulas are read on this iPad.")
        case .gemini where !ready.contains(.gemini):
            L("Until Gemini is set up, formulas are read on this iPad.")
        case .computer:
            L("This iPad reads formulas first. \(checkScope) are sent to your computer.")
        case .gemini:
            L("This iPad reads formulas first. \(checkScope) are sent to Gemini.")
        case .online:
            L("This reader is no longer available. Choose another formula reader.")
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
        .navigationTitle(L("Font"))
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
