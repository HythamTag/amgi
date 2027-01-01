//
//  AskHost.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI

extension View {
    /// Shows the questions about a loop in one of these files, over all of
    /// them.
    /// - Parameter room: what the pens leave free.
    func askWindow(for files: [DocumentModel], tools: WritingTools, room: @escaping (GeometryProxy) -> CGSize) -> some View {
        askWindow(in: { CGRect(origin: .zero, size: room($0)) }, for: files, tools: tools)
    }

    func askWindow(in area: @escaping (GeometryProxy) -> CGRect, for files: [DocumentModel], tools: WritingTools) -> some View {
        modifier(AskHost(files: files, tools: tools, room: area))
    }
}

private struct AskHost: ViewModifier {
    let files: [DocumentModel]
    let tools: WritingTools
    let room: (GeometryProxy) -> CGRect

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var file: DocumentModel? { files.first { $0.asked != nil } }

    func body(content: Content) -> some View {
        content
            .overlay { window }
            // On an iPhone there is no room beside the loop.
            .sheet(item: Binding(get: { sizeClass == .compact ? file?.asked : nil }, set: { if $0 == nil { file?.asked = nil } })) { asked in
                if let file {
                    AskPanel(model: asked, document: file) { file.asked = nil }
                        .penBar(tools, isShown: !asked.isWorking && !asked.isTyping && asked.side == .written)
                        .presentationDetents([.medium, .large])
                        // A question that was written must not go with a stroke
                        // near the edge.
                        .interactiveDismissDisabled(!asked.isUnused)
                }
            }
    }

    @ViewBuilder
    private var window: some View {
        if let file, let asked = file.asked, sizeClass != .compact {
            GeometryReader { space in
                let corner = space.frame(in: .global).origin
                let area = room(space)
                let loop = asked.loop.offsetBy(dx: -corner.x - area.minX, dy: -corner.y - area.minY)
                AskWindow(model: asked, document: file, room: area.size, loop: loop)
                    .frame(width: area.width, height: area.height)
                    .offset(x: area.minX, y: area.minY)
            }
            // Another loop opens another one beside it.
            .id(asked.id)
            .transition(.opacity)
        }
    }
}
