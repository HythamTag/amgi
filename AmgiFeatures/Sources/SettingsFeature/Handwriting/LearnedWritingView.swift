//
//  LearnedWritingView.swift
//  SettingsFeature
//

import Handwriting
import Sharing
import SwiftUI
import Theme

/// What the app knows about someone's hand.
struct LearnedWritingView: View {
    @Shared(.appStorage(ReaderSettings.Keys.learns)) private var learns = true
    @State private var fixes: [LearnedSigns.Fix] = []
    @State private var exampleCount = 0
    @State private var formulaCount = 0
    @State private var confirmsForget = false
    @State private var problem: String?
    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            Section {
                Toggle(L("Learn from my corrections"), isOn: Binding($learns))
            } footer: {
                Text(L("Correct a wrong sign as always. Next time the app knows better. It all stays on this iPad."))
            }
            knownSection
            cardsSection
            samplesSection
            if !fixes.isEmpty || exampleCount > 0 { forgetSection }
        }
        .navigationTitle(L("It Learns My Writing"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private var knownSection: some View {
        Section {
            if fixes.isEmpty {
                Text("Nothing yet. It starts with your first correction.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
            }
            ForEach(fixes.prefix(20)) { fix in
                LabeledContent {
                    Text("\(fix.times) times", bundle: .module)
                } label: {
                    Text("\(TeXSigns.shown(fix.meant)), not \(TeXSigns.shown(fix.read))", bundle: .module)
                        .font(Letters.book.label(size: 20))
                }
            }
        } header: {
            Text(L("What It Knows About My Hand"))
        }
    }

    private var cardsSection: some View {
        Section {
            LabeledContent(L("Formulas on my cards"), value: formulaCount.formatted())
                .accessibilityIdentifier("handwriting.formulas")
        } footer: {
            Text(L("What you write is compared with them, and special words of your cards are known too. When it is not clear, you can tap the right one."))
        }
    }

    private var samplesSection: some View {
        Section {
            NavigationLink { TeachView() } label: { Text(L("Teach It Faster")) }
                .accessibilityIdentifier("handwriting.teach")
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Text("\(exampleCount) of \(LearnedStore.enough) samples", bundle: .module)
                ProgressView(value: Double(min(exampleCount, LearnedStore.enough)), total: Double(LearnedStore.enough))
                    .tint(palette.positive)
            }
            if exampleCount > 0 {
                ShareLink(item: LearnedStore.shared.examplesFile) { Label(L("Export My Samples"), systemImage: "square.and.arrow.up") }
            }
        } header: {
            Text(L("Samples for My Own Reader"))
        } footer: {
            Text(L("A sample is a formula in your hand together with its right text. With \(LearnedStore.enough) of them a computer can train a reader for your writing."))
        }
    }

    private var forgetSection: some View {
        Section {
            Button(L("Forget What It Learned…"), role: .destructive) { confirmsForget = true }
                .confirmationDialog(L("Forget what it learned about your writing?"), isPresented: $confirmsForget, titleVisibility: .visible) {
                    Button(L("Forget"), role: .destructive) { forget() }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text(L("Your corrections and samples are deleted. Your notes stay as they are."))
                }
        } footer: {
            if let problem { Text(problem).foregroundStyle(palette.danger) }
        }
    }

    private func load() {
        fixes = LearnedStore.shared.signs.sorted
        exampleCount = LearnedStore.shared.exampleCount
        formulaCount = KnownFormulaStore.shared.formulas.count
    }

    private func forget() {
        do {
            try LearnedStore.shared.forgetAll()
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
        load()
    }
}
