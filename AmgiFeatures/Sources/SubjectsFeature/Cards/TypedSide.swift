//
//  TypedSide.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme

/// One side of a new card in type. A formula looks as it will on the card; its
/// code is only there while someone changes it.
struct TypedSide: View {
    let hint: String
    @Binding var text: String
    let lines: ClosedRange<Int>
    let id: String
    var html: String? = nil

    @State private var showsCode = false
    /// The first formula waits for the page that draws it.
    @State private var isShown = false
    @FocusState private var isTyping: Bool
    @Environment(\.cardPreview) private var cardPreview

    var body: some View {
        if let html, !showsCode, cardPreview != nil {
            AnswerFace(html: html)
                .environment(\.onCardShown) { isShown = true }
                .frame(height: CardText.height(of: text))
                .overlay { if !isShown { ProgressView() } }
                .simultaneousGesture(TapGesture().onEnded { showsCode = true })
            Button(L("Change the Words"), systemImage: "pencil") { showsCode = true }
                .frame(minHeight: 44)
                .accessibilityIdentifier(id + ".change")
        } else if CardText.hasFormula(text), !showsCode, cardPreview != nil {
            AnswerFace(html: CardText.html(text))
                .environment(\.onCardShown) { isShown = true }
                .frame(height: CardText.height(of: text))
                .overlay { if !isShown { ProgressView() } }
                .simultaneousGesture(TapGesture().onEnded { showsCode = true })
            Button(L("Change the Words"), systemImage: "pencil") { showsCode = true }
                .frame(minHeight: 44)
                .accessibilityIdentifier(id + ".change")
        } else {
            TextField(hint, text: $text, axis: .vertical)
                .lineLimit(lines)
                .padding(AmgiSpacing.md)
                .focused($isTyping)
                // Someone tapped the formula to change it.
                .onAppear { if showsCode { isTyping = true } }
                // Never in the middle of a word: only when the cursor is gone.
                .onChange(of: isTyping) { showsCode = isTyping }
                .accessibilityIdentifier(id)
        }
    }
}
