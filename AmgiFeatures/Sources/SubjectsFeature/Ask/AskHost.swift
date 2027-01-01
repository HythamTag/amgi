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
        modifier(AskHost(files: files, tools: tools, room: { CGRect(origin: .zero, size: room($0)) }, reservesRoom: true))
    }

    func askWindow(
        in area: @escaping (GeometryProxy) -> CGRect, column: @escaping (GeometryProxy) -> CGRect?,
        for files: [DocumentModel], tools: WritingTools
    ) -> some View {
        modifier(AskHost(files: files, tools: tools, room: area, reservesRoom: false, column: column))
    }
}

private struct AskHost: ViewModifier {
    let files: [DocumentModel]
    let tools: WritingTools
    let room: (GeometryProxy) -> CGRect
    let reservesRoom: Bool
    var column: ((GeometryProxy) -> CGRect?)?

    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(AskWindow.dockKey) private var dock = VideoDock.window
    @AppStorage(AskWindow.shareKey) private var share = VideoLook.half

    private var file: DocumentModel? { files.first { $0.asked != nil } }

    func body(content: Content) -> some View {
        GeometryReader { space in
            let stack = column?(space)
            let area = stack ?? room(space)
            ZStack(alignment: .topLeading) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(dockRoom(in: area))
                window(in: space, area: area, stacked: stack != nil)
            }
        }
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

    private func dockRoom(in area: CGRect) -> EdgeInsets {
        guard reservesRoom, file != nil, sizeClass != .compact, dock != .window else { return EdgeInsets() }
        let share = AskPlace.dockShare(share, on: dock, in: area.size)
        return dock.room(of: share, in: area.size, isBare: false)
    }

    @ViewBuilder
    private func window(in space: GeometryProxy, area: CGRect, stacked: Bool) -> some View {
        if let file, let asked = file.asked, sizeClass != .compact {
            let corner = space.frame(in: .global).origin
            let loop = asked.loop.offsetBy(dx: -corner.x - area.minX, dy: -corner.y - area.minY)
            AskWindow(
                model: asked, document: file, room: area.size, loop: loop, stacked: stacked,
                origin: CGPoint(x: corner.x + area.minX, y: corner.y + area.minY)
            )
            .frame(width: area.width, height: area.height)
            .offset(x: area.minX, y: area.minY)
            // Another loop opens another one beside it.
            .id(asked.id)
            .transition(.opacity)
        }
    }
}
