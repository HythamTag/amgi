//
//  ReaderSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import Sharing
import SwiftUI
import Theme
import AppCore
import AppShared

/// Tight subset of DreamAfar's reader display preferences. Keys are
/// already declared in `ReaderPreferences.Keys`; this view binds the
/// most-used ones to controls. Popup styling, custom colours, vertical-
/// layout, and per-page padding details are deferred — they need their
/// own pass and weren't gating any current user flow.
struct ReaderSettingsView: View {
    @Shared(.appStorage(ReaderPreferences.Keys.showTab))
    private var showTab: Bool = true

    @Shared(.appStorage(ReaderPreferences.Keys.tapLookup))
    private var tapLookup: Bool = true

    // Display — chapter reader CSS pulls these via ChapterReaderStyle.
    @Shared(.appStorage(ReaderPreferences.Keys.selectedFont))
    private var selectedFontRaw: String = ReaderFontOption.defaultValue

    @Shared(.appStorage(ReaderPreferences.Keys.fontSize))
    private var fontSize: Double = 17

    @Shared(.appStorage(ReaderPreferences.Keys.lineHeight))
    private var lineHeight: Double = 1.5

    @Shared(.appStorage(ReaderPreferences.Keys.horizontalPadding))
    private var horizontalPadding: Double = 18

    @Shared(.appStorage(ReaderPreferences.Keys.verticalPadding))
    private var verticalPadding: Double = 16

    @Shared(.appStorage(ReaderPreferences.Keys.justifyText))
    private var justifyText: Bool = false

    @Shared(.appStorage(ReaderPreferences.Keys.themeMode))
    private var themeModeRaw: String = "system"

    @Shared(.appStorage(ReaderPreferences.Keys.customTextColor))
    private var customTextColorHex: String = "#1F2A26"

    @Shared(.appStorage(ReaderPreferences.Keys.customBackgroundColor))
    private var customBackgroundColorHex: String = "#FAF7F2"

    @Shared(.appStorage(ReaderPreferences.Keys.customHintColor))
    private var customHintColorHex: String = "#777777"

    @Shared(.appStorage(ReaderPreferences.Keys.characterSpacing))
    private var characterSpacing: Double = 0

    @Shared(.appStorage(ReaderPreferences.Keys.avoidPageBreak))
    private var avoidPageBreak: Bool = true

    @Shared(.appStorage(ReaderPreferences.Keys.hideFurigana))
    private var hideFurigana: Bool = false

    // Top bar.
    @Shared(.appStorage(ReaderPreferences.Keys.showTitle))
    private var showTitle: Bool = true

    @Shared(.appStorage(ReaderPreferences.Keys.showPercentage))
    private var showPercentage: Bool = true

    @Shared(.appStorage(ReaderPreferences.Keys.showProgressTop))
    private var showProgressTop: Bool = false

    @Shared(.appStorage(ReaderPreferences.Keys.verticalLayout))
    private var verticalLayout: Bool = false

    @Shared(.appStorage(ReaderPreferences.Keys.popupDebugInfoEnabled))
    private var debugInfoEnabled: Bool = false

    // Lookup popup styling.
    @Shared(.appStorage(ReaderPreferences.Keys.popupHeight))
    private var popupHeight: Double = 60
    @Shared(.appStorage(ReaderPreferences.Keys.popupFullWidth))
    private var popupFullWidth: Bool = false
    @Shared(.appStorage(ReaderPreferences.Keys.popupSwipeToDismiss))
    private var popupSwipeToDismiss: Bool = true
    @Shared(.appStorage(ReaderPreferences.Keys.popupCollapseDictionaries))
    private var popupCollapseDictionaries: Bool = false
    @Shared(.appStorage(ReaderPreferences.Keys.popupCompactGlossaries))
    private var popupCompactGlossaries: Bool = false
    @Shared(.appStorage(ReaderPreferences.Keys.popupFontSize))
    private var popupFontSize: Double = 17
    @Shared(.appStorage(ReaderPreferences.Keys.popupContentFontSize))
    private var popupContentFontSize: Double = 17
    @Shared(.appStorage(ReaderPreferences.Keys.popupKanaFontSize))
    private var popupKanaFontSize: Double = 15
    @Shared(.appStorage(ReaderPreferences.Keys.popupFrequencyFontSize))
    private var popupFrequencyFontSize: Double = 12
    @Shared(.appStorage(ReaderPreferences.Keys.popupDictionaryNameFontSize))
    private var popupDictionaryNameFontSize: Double = 11

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            readerTabSection
            displaySection
            themeSection
            toolbarSection
            popupSection
        }
        .navigationTitle(L("Reader Display"))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Reader tab & lookup

    /// "Reader Tab" and "Lookup" were a section each for one toggle apiece;
    /// the design's grouping reads better with both under one header.
    private var readerTabSection: some View {
        Section {
            Toggle(L("Show Reader tab"), isOn: Binding($showTab))
            Toggle(L("Tap word to look up"), isOn: Binding($tapLookup))
        } header: {
            Text(L("Reader"))
        }
    }

    // MARK: - Display

    private var displaySection: some View {
        Section {
            Picker(L("Font"), selection: Binding($selectedFontRaw)) {
                ForEach(ReaderFontOption.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            SettingsStepperRow(
                title: L("Font size"),
                value: Binding($fontSize),
                range: 12...32,
                step: 1
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Line height"),
                value: Binding($lineHeight),
                range: 1.0...2.5,
                step: 0.1
            ) { String(format: "%.1f", $0) }
            SettingsStepperRow(
                title: L("Horizontal padding"),
                value: Binding($horizontalPadding),
                range: 0...64,
                step: 2
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Vertical padding"),
                value: Binding($verticalPadding),
                range: 0...64,
                step: 2
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Letter spacing"),
                value: Binding($characterSpacing),
                range: -5...20,
                step: 1
            ) { String(format: "%.2fem", $0 / 100) }
            Toggle(L("Justify text"), isOn: Binding($justifyText))
            Toggle(L("Avoid breaking paragraphs"), isOn: Binding($avoidPageBreak))
            Toggle(L("Hide furigana / ruby"), isOn: Binding($hideFurigana))
            Toggle(L("Vertical writing (CJK)"), isOn: Binding($verticalLayout))
        } header: {
            Text(L("Display"))
        }
    }

    // MARK: - Theme

    private var themeSection: some View {
        Section {
            Picker(L("Theme"), selection: Binding($themeModeRaw)) {
                ForEach(ReaderThemeMode.allCases) { mode in
                    Text(mode.label).tag(mode.rawValue)
                }
            }

            if themeModeRaw == ReaderThemeMode.custom.rawValue {
                // Hex string ↔ Color bridge: ColorPicker writes a
                // Color, we round-trip through #RRGGBB so the value
                // persists in @Shared and slots into the chapter
                // reader's CSS without further conversion.
                ColorPicker(L("Text colour"), selection: hexBinding(for: $customTextColorHex, fallback: palette.textPrimary), supportsOpacity: false)
                ColorPicker(L("Background colour"), selection: hexBinding(for: $customBackgroundColorHex, fallback: palette.background), supportsOpacity: false)
                if !hideFurigana {
                    ColorPicker(L("Furigana / hint colour"), selection: hexBinding(for: $customHintColorHex, fallback: palette.textSecondary), supportsOpacity: false)
                }
            }
        } header: {
            Text(L("Theme"))
        }
    }

    // MARK: - Toolbar

    private var toolbarSection: some View {
        Section {
            Toggle(L("Show chapter title"), isOn: Binding($showTitle))
            Toggle(L("Show percentage"), isOn: Binding($showPercentage))
            Toggle(L("Top progress bar"), isOn: Binding($showProgressTop))
            Toggle(L("Debug overlay"), isOn: Binding($debugInfoEnabled))
        } header: {
            Text(L("Toolbar"))
        }
    }

    // MARK: - Lookup popup

    private var popupSection: some View {
        Section {
            Toggle(L("Full-screen popup"), isOn: Binding($popupFullWidth))
            if !popupFullWidth {
                SettingsStepperRow(
                    title: L("Popup height"),
                    value: Binding($popupHeight),
                    range: 30...95,
                    step: 5
                ) { "\(Int($0))%" }
            }
            Toggle(L("Swipe-down handle"), isOn: Binding($popupSwipeToDismiss))
            Toggle(L("Collapse dictionaries"), isOn: Binding($popupCollapseDictionaries))
            Toggle(L("Compact glossaries"), isOn: Binding($popupCompactGlossaries))
            SettingsStepperRow(
                title: L("Body font"),
                value: Binding($popupFontSize),
                range: 11...28,
                step: 1
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Definition font"),
                value: Binding($popupContentFontSize),
                range: 11...28,
                step: 1
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Reading font"),
                value: Binding($popupKanaFontSize),
                range: 9...24,
                step: 1
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Frequency font"),
                value: Binding($popupFrequencyFontSize),
                range: 8...20,
                step: 1
            ) { "\(Int($0))pt" }
            SettingsStepperRow(
                title: L("Dictionary header"),
                value: Binding($popupDictionaryNameFontSize),
                range: 8...20,
                step: 1
            ) { "\(Int($0))pt" }
        } header: {
            Text(L("Lookup Popup"))
        }
    }
}

extension ReaderSettingsView {
    fileprivate func hexBinding(
        for shared: Shared<String>,
        fallback: Color
    ) -> Binding<Color> {
        Binding(
            get: { ReaderThemeColor.color(fromHex: shared.wrappedValue, fallback: fallback) },
            set: { newColor in shared.withLock { $0 = ReaderThemeColor.hex(from: newColor) } }
        )
    }
}

extension ReaderThemeMode {
    var label: String {
        switch self {
        case .system: return L("Match system")
        case .eyeCare: return L("Eye-care")
        case .sepia: return L("Sepia")
        case .custom: return L("Custom")
        }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { ReaderSettingsView() }
}
#endif
