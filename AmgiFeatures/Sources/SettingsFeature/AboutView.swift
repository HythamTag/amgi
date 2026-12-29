//
//  AboutView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import Theme

struct AboutView: View {
    private var appVersion: String {
        let bundle = Bundle.main
        let short = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        SettingsPage {
            Section {
                LabeledContent(L("Version"), value: appVersion)
                LabeledContent(L("Korean origin"), value: L("암기 — memorization"))
                Link(destination: URL(string: "https://github.com/antigluten/amgi")!) {
                    LabeledContent(L("Source Code"), value: "antigluten/amgi")
                }
            } header: {
                Text("Amgi")
            } footer: {
                Text(L("This is a modified version, with handwriting and a new layout. It is not the version its original authors publish."))
            }

            Section {
                LabeledContent(L("Anki engine"), value: "ankitects/anki")
                LabeledContent(L("Reads your formulas"), value: "TexTeller, TeXlet")
                LabeledContent(L("Draws formulas"), value: "MathJax")
                Link(destination: URL(string: "https://github.com/antigluten/amgi/blob/main/CONTRIBUTORS.md")!) {
                    LabeledContent(L("Community"), value: L("Contributors"))
                }
            } header: {
                Text(L("Acknowledgements"))
            } footer: {
                VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                    Text(L("Amgi is free software under AGPL-3.0; the full source of every release is at github.com/antigluten/amgi. It uses the official Anki Rust backend, which remains the work of its authors."))
                    Text(L("Anki is a registered trademark of Anki Software LLC. Amgi is not affiliated with or endorsed by Anki Software LLC."))
                }
            }
        }
        .navigationTitle(L("About"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { AboutView() }
}
#endif
