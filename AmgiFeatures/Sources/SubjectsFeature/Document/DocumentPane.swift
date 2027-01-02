//
//  DocumentPane.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import SwiftUI
import Theme
import UI

/// The pages of one open file with everything that belongs to them: the menu
/// at a loop, the bar of a map, the paper of a derivation, new cards. Two files
/// side by side have one each.
struct DocumentPane: View {
    /// The cards are read again after every change of the collection, and
    /// sorted again when the pages of a notebook change.
    private struct CardsKey: Equatable {
        let generation: Int?
        let sheets: [UUID]
        let round: Int
    }

    /// The words are read again after something went on a map.
    private struct WordsKey: Equatable {
        let isOn: Bool
        let isOnItsWay: Bool
    }

    @Bindable var model: DocumentModel
    @Bindable var actions: DocumentActions
    /// The whole width of an iPad: room for a derivation beside the page.
    let isRoomy: Bool
    /// `nil` where a round of cards can't start.
    let onStudy: ((DeckID) -> Void)?
    /// Shows everything that was found in it.
    let onFound: () -> Void

    /// The loop in the coordinates of the page view: its menu points there.
    @State private var loopFrame = CGRect.zero
    @State private var wordFrame = CGRect.zero
    /// Of the pages, on the screen.
    @State private var corner = CGPoint.zero
    @AppStorage(LiveType.key) private var defaultLiveType = false
    @AppStorage(WordLinks.key) private var linksWords = true
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// In parts: all of it at once is too much for the compiler.
    var body: some View {
        withMaps(withMakers(sides))
            .task {
                model.map?.pen.opened()
                guard model.asksForMap else { return }
                model.asksForMap = false
                actions.makesMap = true
            }
            .task(id: CardsKey(generation: model.cards?.generation, sheets: model.index.sheets.map(\.id), round: model.round)) {
                await model.cards?.load(for: model)
            }
            .task {
                // Not while the pages still come up.
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await model.repair.run(model.index, in: model.folder.url)
            }
            .task(id: WordsKey(isOn: linksWords, isOnItsWay: actions.mapPiece != nil || actions.makesMap)) {
                await model.words.load(for: model, isOn: linksWords)
            }
    }

    // MARK: Pages and derivation

    private var sides: some View {
        let layout = isRoomy ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            pages
            if let derivation = model.openDerivation {
                Divider()
                DerivationPanel(
                    model: model, derivation: derivation, onMakeCard: { actions.makeCard(from: derivation) },
                    onPutOnMap: model.maps == nil || model.map != nil ? nil : {
                        actions.mapPiece = Piece(id: UUID(), page: derivation.page, rect: derivation.rect)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var pages: some View {
        DocumentPages(model: model, content: DocumentPages.Content(model: model, accent: palette.accent), onPiece: { piece, frame in
            if model.isLooping { return model.looped(piece, at: frame.offsetBy(dx: corner.x, dy: corner.y)) }
            loopFrame = frame
            model.take(piece)
        }, onWord: { word, frame in
            wordFrame = frame
            model.openWord = word
        })
        .id(PagesID(model: ObjectIdentifier(model), round: model.round))
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { corner = $0 }
        // Whoever takes another pen is done with what has the frame.
        .onChange(of: model.tools.box.held) { _, held in if held != .lasso { model.stopChoosing() } }
        .onChange(of: model.isLooping) { if model.isLooping { model.stopChoosing() } }
        .popover(item: $model.piece, attachmentAnchor: .rect(.rect(loopFrame))) { piece in
            PieceMenu(
                isOnBoard: model.isBoard, hasMaps: model.maps != nil && model.map == nil, isWords: !piece.text.isEmpty,
                hasWords: model.printedWords(in: piece) != nil, tint: model.canHighlight ? .some(model.tint(of: piece)) : nil
            ) { tint in
                actions.colour(piece, tint)
            } onChoose: { actions.choose($0, for: piece) }
                .letsGoAtOnce()
        }
        .popover(item: $model.openWord, attachmentAnchor: .rect(.rect(wordFrame))) { word in
            if let maps = model.maps {
                WordMeaningView(link: word, folder: maps.folder(of: word.map).url, canStudy: onStudy != nil) {
                    actions.choose($0, for: word, maps, onStudy)
                }
                .letsGoAtOnce()
            }
        }
        .overlay { if model.piece != nil || model.openWord != nil { PanelShade(onTouch: closeMenus) } }
        .modifier(MapChrome(
            model: model, onStudy: onStudy, onCard: { actions.makeCard(of: $0) },
            onSlide: { actions.grant(.source($0)) }, onTomorrow: { actions.askTomorrow($0) },
            onDone: { actions.say($0, undo: $1) }
        ))
        .modifier(HandsHint(model: model))
        // Where the pens or the bar of a map lie along the lower edge, it is
        // above.
        .overlay(alignment: isRoomy || (!model.hasCompany && isFreeBelow) ? .bottomTrailing : .topTrailing) {
            if model.isBoard, !model.isLooping { BoardZoomBar(model: model) }
        }
        .overlay(alignment: .bottomLeading) {
            StudyClock(clock: $model.clock)
                .padding(.bottom, model.tools.room)
        }
        .overlay(alignment: .top) { if model.saysLoop { loopHint } }
        .overlay(alignment: .top) { if model.mode == .test, !model.isLooping, model.map == nil, model.found == nil { testHint } }
        .overlay(alignment: .top) {
            if let found = model.found, !model.isLooping { FoundBar(model: model, found: found, onList: onFound) }
        }
    }

    private func closeMenus() {
        model.piece = nil
        model.openWord = nil
    }

    private var isFreeBelow: Bool {
        model.mode != .write && model.openDerivation == nil && (model.map == nil || sizeClass != .compact)
    }

    private var loopHint: some View {
        let text = switch model.loopGoal {
        case _ where model.map?.picksBoxes == true: L("Draw a loop around the boxes you want")
        case .cover: L("Draw a loop around what to hide")
        case .question: L("Circle the question, here or on another page")
        case .answer: L("Circle the answer, here or on another page")
        case .ask: L("Circle what you want to ask about")
        }
        return DocumentHint(text) {
            Button(L("Cancel")) { model.stopLooping() }
        }
    }

    /// Without covers there is nothing to test, so it says how to make one.
    @ViewBuilder
    private var testHint: some View {
        if model.index.covers.isEmpty {
            DocumentHint(L("Nothing is covered yet")) {
                Button(L("Cover a Piece")) { model.loopToCover() }
            }
        } else if !model.liftedCovers.isEmpty {
            DocumentHint(L("\(model.liftedCovers.count) of \(model.index.covers.count) shown")) {
                Button(L("Hide All Again")) { model.hideAllAgain() }
            }
        }
    }

    // MARK: Sheets

    /// Cards, formulas and type.
    private func withMakers(_ view: some View) -> some View {
        view
            .sheet(item: $actions.shared) { ShareSheet(items: [$0.item]) }
            .sheet(item: $actions.cardMaker) { maker in
                CardMakerSheet(model: maker, tools: model.tools) { deck in
                    let name = deck.title
                    actions.say(L("Card added to \(name)"))
                }
            }
            .sheet(item: $actions.formula) { FormulaSheet(request: $0) }
            .background {
                if model.needsPasteFormulas {
                    FormulaWebView(page: model.formulas).frame(width: 600, height: 200).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
                }
                if let live = model.liveType { FormulaWebView(page: live.pictures).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true) }
                if let pen = model.map?.pen, model.mode == .write || pen.isAwake {
                    FormulaWebView(page: pen.pictures).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
                }
                if model.repair.isAwake {
                    FormulaWebView(page: model.repair.page).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onChange(of: model.index.turnsWritingIntoType ?? defaultLiveType, initial: true) { _, isOn in
                model.setLiveType(isOn)
            }
            .sheet(item: $actions.typeMaker) { maker in
                TypeSheet(model: maker, folder: model.folder) { text, keeps in
                    guard try model.turnIntoType(text, strokes: maker.strokes, colour: maker.colour, on: maker.page, keeps: keeps) != nil
                    else { throw TypeMakerError.selectionChanged }
                    if keeps { model.liveType?.markKept(maker.strokes) }
                }
            }
    }

    /// What goes on a map.
    private func withMaps(_ view: some View) -> some View {
        view
            .sheet(item: $actions.summary) { summary in
                SummarySheet(model: summary, document: model) { actions.goOn(with: summary, $0) }
            }
            .sheet(item: $actions.mapPiece) { piece in
                if let maps = model.maps {
                    PutOnMapSheet(model: model, maps: maps, piece: piece, summary: actions.mapSummary?.piece.id == piece.id ? actions.mapSummary : nil) { done in
                        actions.say(L("It is on the map “\(done.map.name)”")) {
                            actions.perform { try model.change(done.map, of: maps) { $0.remove([done.box]) } }
                        }
                    }
                }
            }
            .sheet(isPresented: $actions.makesMap) {
                if let maps = model.maps {
                    LectureMapSheet(model: model, maps: maps) { file in actions.grant(.source(maps.source(of: file))) }
                }
            }
            .onChange(of: model.wish, initial: true) { _, wish in
                guard let wish else { return }
                model.wish = nil
                actions.grant(wish)
            }
    }
}
