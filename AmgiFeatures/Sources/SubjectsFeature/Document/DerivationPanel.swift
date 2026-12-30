//
//  DerivationPanel.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// A side page: on top the piece that it belongs to, below it paper without an
/// end.
struct DerivationPanel: View {
    /// Narrower than a slide, so that the pen is as thick as on the slide
    /// beside it.
    static let paperWidth: CGFloat = 700

    /// Writing it again from memory: first without the steps, then with them.
    private enum Test { case off, writing, comparing }

    let model: DocumentModel
    let derivation: Derivation
    let onMakeCard: () -> Void
    /// `nil` where it is on a map already.
    var onPutOnMap: (() -> Void)?

    @Environment(\.palette) private var palette
    @Environment(\.pageColour) private var pageColour
    @State private var formula: UIImage?
    @State private var test = Test.off
    @State private var attempt = PKDrawing()
    @State private var isRenaming = false
    @State private var newTitle = ""
    @State private var confirmsDelete = false
    /// The same as type. `nil` while the paper shows the ink.
    @State private var typed: Typed?

    private struct Typed {
        let derivation: UUID
        let pen: PenText
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            formulaPicture
            Divider()
            paper
        }
        .background(palette.surface)
        .task(id: derivation.id) {
            typed = nil
            if model.testedDerivation == derivation.id {
                model.testedDerivation = nil
                startTest()
            }
            if let reading = model.folder.reading(of: derivation.id), reading.isShown { showType(reading) }
            await loadFormula()
        }
        .alert(L("Rename Side Page"), isPresented: $isRenaming) {
            TextField(kind.name, text: $newTitle)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Rename")) { model.rename(derivation, to: newTitle) }
        }
        .alert(L("Delete this side page?"), isPresented: $confirmsDelete) {
            Button(L("Delete"), role: .destructive) { model.delete(derivation) }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            if isInBox {
                Text("Its writing goes too. “Undo” on the map brings it back.", bundle: .module)
            } else {
                Text("Its writing is deleted too. The document stays as it is.", bundle: .module)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: AmgiSpacing.md) {
            Group {
                if isInBox { Image(systemName: "scroll") } else { Text(verbatim: "\(model.index.number(of: derivation))") }
            }
            .amgiFont(.captionBold)
            .foregroundStyle(palette.onAccent)
            .frame(width: 30, height: 30)
            .background(kind.tint.color(in: .light), in: .circle)
            .accessibilityHidden(true)
            Text(title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: AmgiSpacing.sm)
            testButton
            Menu {
                Picker(L("Kind"), selection: Binding(get: { kind.id }, set: { model.setKind($0, of: derivation) })) {
                    ForEach(kinds) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("subjects.derivation.kind")
                Button(typed == nil ? L("Turn Into Type") : L("Back to My Writing"), systemImage: typed == nil ? WritingSign.type : WritingSign.back) {
                    if typed == nil { showType(model.folder.reading(of: derivation.id)) } else { leaveType() }
                }
                .disabled(!model.writtenDerivations.contains(derivation.id))
                .accessibilityIdentifier("subjects.derivation.typed")
                Button(L("New Card…"), systemImage: "rectangle.stack.badge.plus", action: onMakeCard)
                    .disabled(!model.writtenDerivations.contains(derivation.id))
                if let onPutOnMap {
                    Button(L("Put on a Map…"), systemImage: NotebookKind.map.symbol, action: onPutOnMap)
                        .disabled(!model.writtenDerivations.contains(derivation.id))
                }
                Button(L("Rename…"), systemImage: "pencil") {
                    newTitle = model.index.map?.derivation(derivation.id)?.title ?? derivation.title
                    isRenaming = true
                }
                Button(L("Delete…"), systemImage: "trash", role: .destructive) { confirmsDelete = true }
            } label: {
                Label(L("Side Page Options"), systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            PanelCloseButton(L("Close Side Page")) { model.closeDerivation() }
                .accessibilityIdentifier("subjects.derivation.close")
        }
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.sm)
        .padding(.vertical, AmgiSpacing.xs)
    }

    private var title: String {
        switch test {
        case .off: model.title(of: derivation)
        case .writing: L("From memory")
        case .comparing: L("Compare")
        }
    }

    @ViewBuilder
    private var testButton: some View {
        switch test {
        case .off:
            Button(L("Test Me"), action: startTest)
            .buttonStyle(.bordered)
            .disabled(!model.writtenDerivations.contains(derivation.id))
            .accessibilityIdentifier("subjects.derivation.test")
        case .writing:
            Button(L("Show My Page")) { test = .comparing }
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("subjects.derivation.compare")
        case .comparing:
            Button(L("Done")) { test = .off }
                .buttonStyle(.amgiProminent)
        }
    }

    private func startTest() {
        attempt = PKDrawing()
        test = .writing
    }

    // MARK: Formula

    private var formulaPicture: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Button {
                model.show(page: derivation.page, rect: derivation.rect)
            } label: {
                Text(from)
                    .amgiFont(.caption)
            }
            Group {
                if let formula {
                    Image(uiImage: formula)
                        .resizable()
                        .scaledToFit()
                } else {
                    Rectangle()
                        .fill(palette.surface)
                        .aspectRatio(max(derivation.rect.width / max(derivation.rect.height, 1), 1), contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 150, alignment: .leading)
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
            .accessibilityLabel(from)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.bottom, AmgiSpacing.md)
    }

    private var isInBox: Bool { model.isInBox(derivation) }

    private var kind: SidePageKind { SidePageKind.of(derivation.kind) }

    /// Also the one it has, when that is not offered any more.
    private var kinds: [SidePageKind] {
        let offered = SidePageKind.offered()
        return offered.contains { $0.id == kind.id } ? offered : offered + [kind]
    }

    private var from: String { isInBox ? L("The box on the map") : L("From page \(model.index.name(of: derivation.page))") }

    private func loadFormula() async {
        test = .off
        formula = nil
        if isInBox { return formula = await model.picture(page: derivation.page, rect: derivation.rect) }
        let area = derivation.rect.insetBy(dx: -8, dy: -8)
        formula = await model.renderer.image(
            of: model.look(of: derivation.page), region: area, pixels: min(area.width * 3, 3000), ink: model.inkData(of: derivation.page)
        )
    }

    // MARK: Paper

    private var key: InkKey { .derivation(derivation.id) }

    private var inkPaper: some View {
        PaperCanvas(drawing: model.drawing(for: key), tools: model.tools, width: Self.paperWidth, paper: kind.paper) { [model, key] in
            model.record($0, for: key)
        }
        .id(derivation.id)
    }

    // MARK: Type

    private func showType(_ old: SavedReading?) {
        model.save()
        var reading = old ?? SavedReading(lines: [], isShown: true)
        reading.isShown = true
        typed = Typed(derivation: derivation.id, pen: PenText(ink: model.drawing(for: key), reading: reading))
    }

    private func leaveType() {
        guard let typed else { return }
        var reading = typed.pen.reading
        reading.isShown = false
        model.folder.save(reading, of: typed.derivation)
        self.typed = nil
    }

    private func typePaper(_ pen: PenText) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Button(L("Back to My Writing"), systemImage: WritingSign.back, action: leaveType)
                .amgiFont(.body)
                .buttonStyle(.bordered)
                .padding([.top, .horizontal], AmgiSpacing.md)
                .accessibilityIdentifier("subjects.derivation.ink")
            PenTextResult(pen: pen)
        }
            // The pens lie over the lower end.
            .padding(.bottom, WritingTools.barHeight)
            .background(Color(uiColor: pageColour.tint.color))
            .onChange(of: pen.isReading) { _, isReading in
                if !isReading { model.folder.save(pen.reading, of: derivation.id) }
            }
            .onChange(of: pen.maker?.changes) { model.folder.save(pen.reading, of: derivation.id) }
    }

    @ViewBuilder
    private var paper: some View {
        switch test {
        case .off:
            if let typed, typed.derivation == derivation.id { typePaper(typed.pen) } else { inkPaper }
        case .writing:
            PaperCanvas(drawing: PKDrawing(), tools: model.tools, width: Self.paperWidth) { attempt = $0 }
                .id("test")
        case .comparing:
            ScrollView {
                VStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                    InkPicture(title: L("From memory"), drawing: attempt)
                    InkPicture(title: L("Your page"), drawing: model.drawing(for: key))
                }
                .padding(AmgiSpacing.lg)
            }
            .contentMargins(.bottom, WritingTools.barHeight, for: .scrollContent)
            .background(palette.background)
        }
    }
}

/// Writing to read, not to change.
private struct InkPicture: View {
    let title: String
    let drawing: PKDrawing

    @Environment(\.palette) private var palette
    @Environment(\.pageColour) private var pageColour
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Group {
                if let picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: picture.size.width, alignment: .leading)
                } else {
                    Text("Nothing written", bundle: .module)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .padding(AmgiSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: pageColour.tint.color), in: .rect(cornerRadius: AmgiRadius.inset))
        }
        .task(id: pageColour) { picture = drawing.picture(isDark: pageColour.tint.isDark) }
    }
}
