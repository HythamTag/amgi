//
//  HandwritingSettingsView.swift
//  SettingsFeature
//

import Handwriting
import Sharing
import SwiftUI
import Theme

/// Who turns handwriting into type, and how.
struct HandwritingSettingsView: View {
    @Shared(.appStorage(ReaderSettings.Keys.place)) private var place = ReaderSettings.Place.automatic
    @Shared(.appStorage(ReaderSettings.Keys.model)) private var model = FormulaModel.texlet
    @Shared(.appStorage(ReaderSettings.Keys.languages)) private var languages = ReaderSettings.Languages.english
    @Shared(.appStorage(ReaderSettings.Keys.marksUnsure)) private var marksUnsure = true
    @Shared(.appStorage(ReaderSettings.Keys.whileWriting)) private var whileWriting = false
    @Shared(.appStorage(ReaderSettings.Keys.letters)) private var letters = Letters.friendly
    @State private var hasToken = false
    @State private var correctionCount = 0

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            readerSection
            wordsSection
            resultSection
            whileWritingSection
        }
        .navigationTitle(L("Turn Into Type"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            hasToken = OnlineToken.value != nil
            correctionCount = LearnedStore.shared.signs.fixes.reduce(0) { $0 + $1.times }
        }
    }

    private var readerSection: some View {
        Section {
            Picker(L("Reader"), selection: Binding($place)) {
                ForEach(ReaderSettings.Place.allCases) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("handwriting.place")
            NavigationLink { OnlineReaderView() } label: {
                LabeledContent(L("Online Reader"), value: hasToken ? L("Ready") : L("Not set up"))
            }
            .accessibilityIdentifier("handwriting.online")
            NavigationLink { DeviceReaderView() } label: { LabeledContent(L("Reader on This iPad"), value: model.name) }
                .accessibilityIdentifier("handwriting.device")
        } header: {
            Text(L("Who Reads My Formulas"))
        } footer: {
            Text(advice)
        }
    }

    private var advice: String {
        switch place {
        case .automatic where hasToken: L("Online with internet, on this iPad without. Loop your writing and choose Turn Into Type.")
        case .automatic, .online: L("The online reader makes fewer mistakes with long formulas. Until you set it up, this iPad reads them.")
        case .device: L("Your formulas never leave this iPad. The online reader makes fewer mistakes with long ones.")
        }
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
        } footer: {
            Text(L("Each line changes when you start the next one. Lines that are not clear stay as you wrote them."))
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
