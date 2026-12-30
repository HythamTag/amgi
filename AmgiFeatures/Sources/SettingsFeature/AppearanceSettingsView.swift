//
//  AppearanceSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import AppCore
import Theme
import UI
import Sharing

struct AppearanceSettingsView: View {
    @Bindable var manager: ThemeManager
    @Shared(.appStorage(AppearancePreferences.Keys.appFont))
    private var appFontRaw: String = AppFont.system.rawValue

    var body: some View {
        SettingsPage {
            Section {
                Picker(L("Appearance"), selection: $manager.appearance) {
                    Text("System", bundle: .module).tag(Appearance.system)
                    Text("Light", bundle: .module).tag(Appearance.light)
                    Text("Dark", bundle: .module).tag(Appearance.dark)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } footer: {
                Text(L("Pages have their own colour: open one, then ⋯ and Page Colour."))
            }

            Section(L("Theme")) {
                ForEach(ThemeRegistry.shared.allThemes(), id: \.id) { data in
                    let id = ThemeID(rawValue: data.id)
                    ThemeRow(themeID: id, label: data.displayName, isSelected: manager.themeID == id) {
                        manager.themeID = id
                    }
                }
            }

            #if os(iOS)
            Section(L("App Icon")) {
                AppIconPicker()
                    .padding(.vertical, AmgiSpacing.sm)
            }
            #endif

            Section {
                Picker(L("App Font"), selection: Binding($appFontRaw)) {
                    Text("System", bundle: .module).tag(AppFont.system.rawValue)
                    Text("Serif", bundle: .module).tag(AppFont.serif.rawValue)
                }
            } footer: {
                Text(L("For the words of the app. Your cards keep their own font."))
            }
        }
        .navigationTitle(L("Look"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A theme with a sample of its colours; the checkmark is the selection.
private struct ThemeRow: View {
    let themeID: ThemeID
    let label: String
    let isSelected: Bool
    let onTap: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AmgiSpacing.md) {
                swatch
                Text(label).foregroundStyle(palette.textPrimary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.accent)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var swatch: some View {
        let preview = ThemeRegistry.shared.palette(id: themeID, scheme: colorScheme)
        return HStack(spacing: 0) {
            ForEach(Array([preview.background, preview.surface, preview.accent].enumerated()), id: \.offset) {
                $0.element
            }
        }
        .frame(width: 60, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
                .strokeBorder(preview.border)
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG

#Preview("Vivid Light") {
    NavigationStack { AppearanceSettingsView(manager: ThemeManager(defaults: UserDefaults(suiteName: "preview-vivid-light")!)) }
        .environment(\.palette, ThemeRegistry.shared.palette(id: .vivid, scheme: .light))
        .preferredColorScheme(.light)
}

#Preview("Muted Dark") {
    NavigationStack { AppearanceSettingsView(manager: ThemeManager(defaults: UserDefaults(suiteName: "preview-muted-dark")!)) }
        .environment(\.palette, ThemeRegistry.shared.palette(id: .muted, scheme: .dark))
        .preferredColorScheme(.dark)
}
#endif
