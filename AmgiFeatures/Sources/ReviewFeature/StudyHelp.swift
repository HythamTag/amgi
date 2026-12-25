//
//  StudyHelp.swift
//  ReviewFeature
//

import AnkiKit
import ReviewCore
import SwiftUI

/// The sheets that help with a hard card. They are apart from `ReviewContent`
/// so that its body stays small enough for the compiler.
struct StudyHelp<Earlier: View, Overlay: View, Missed: View, Slide: View>: ViewModifier {
    @Bindable var session: ReviewSession
    /// Without room for a panel beside the card.
    let isCompact: Bool
    @Binding var showsEarlier: Bool
    @Binding var showsOverlay: Bool
    @Binding var missedSlide: NoteID?
    @ViewBuilder let earlier: () -> Earlier
    @ViewBuilder let overlay: () -> Overlay
    @ViewBuilder let missed: (MissedCard) -> Missed
    @ViewBuilder let slide: (NoteID) -> Slide
    let afterMissed: () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { showsEarlier && isCompact }, set: { showsEarlier = $0 })) {
                earlier().presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showsOverlay) { overlay() }
            .sheet(item: $session.missedCard, onDismiss: afterMissed) { missed($0) }
            .sheet(isPresented: Binding(get: { missedSlide != nil }, set: { if !$0 { missedSlide = nil } })) {
                if let missedSlide { slide(missedSlide).presentationDetents([.medium, .large]) }
            }
    }
}
