//
//  BoardModel.swift
//  SubjectsFeature
//

import CoreGraphics
import PencilKit

extension WritingIndex {
    /// Everything that is on a page, or `nil` when it is empty.
    /// - Parameter map: where its boxes lie.
    func contentRect(of page: Int, ink: PKDrawing?, map: CGRect? = nil) -> CGRect? {
        var rects = items.filter { $0.page == page }.map(\.shownRect) + covers.filter { $0.page == page }.map(\.rect)
        if let ink, !ink.strokes.isEmpty { rects.append(ink.bounds) }
        if let map { rects.append(map) }
        return rects.dropFirst().reduce(rects.first) { $0?.union($1) }
    }
}

/// A board: a notebook with one free page. It has no sheets, so it knows
/// where someone was, and it grows by itself.
extension DocumentModel {
    var isBoard: Bool { layout.isBoard }

    var contentRect: CGRect? { index.contentRect(of: 0, ink: drawing(for: key(of: 0)), map: map?.plan.bounds) }

    /// Where it opens: as it was left, or else in the middle.
    var boardView: BoardView {
        if let last = index.boardView { return last }
        let middle = CGPoint(x: layout.size.width / 2, y: layout.size.height / 2)
        return BoardView(center: contentRect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? middle, zoom: 1)
    }

    func boardShows(_ view: BoardView) {
        guard isBoard, view != index.boardView else { return }
        changeIndex { $0.boardView = view }
    }

    /// There is always empty paper to the right and below.
    func growBoard() {
        guard let content = contentRect else { return }
        let size = layout.size, near: CGFloat = 2000, more: CGFloat = 6000
        let isRight = content.maxX > size.width - near, isDown = content.maxY > size.height - near
        guard isRight || isDown else { return }
        changePages {
            if isRight { $0.notebook?.pages[0].width = size.width + more }
            if isDown { $0.notebook?.pages[0].height = size.height + more }
        }
    }
}
