//
//  AskWindow.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import SwiftUI
import Theme
import UI

/// The questions and answers about a loop, in a small window beside it. The
/// page stays in sight, and the pens go on writing on it.
struct AskWindow: View {
    static let dockKey = "ask.dock"
    static let shareKey = "ask.share"

    let model: AskModel
    let document: DocumentModel
    /// Between the bar at the top and the pens.
    let room: CGSize
    /// Around the loop, in the same room.
    let loop: CGRect
    let stacked: Bool
    let origin: CGPoint

    @State private var place: WindowPlace?
    @State private var hasResized = false
    @State private var firstHeight: CGFloat = 240
    @State private var whole = CGSize.zero
    @AppStorage("ask.size") private var factor = 1.0
    @AppStorage(Self.dockKey) private var dock = VideoDock.window
    @AppStorage(Self.shareKey) private var share = VideoLook.half

    private static let size = CGSize(width: 400, height: 500)
    private static let placeKey = "ask.place"

    private var savedPlace: WindowPlace? {
        guard
            let saved = UserDefaults.standard.dictionary(forKey: Self.placeKey),
            saved["id"] as? String == String(describing: model.id),
            let numbers = saved["place"] as? [Double],
            numbers.count == 4
        else { return nil }
        return WindowPlace(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    private var initialPlace: WindowPlace {
        let room = whole == .zero ? self.room : whole
        let factor = CGFloat(min(max(factor, 0.8), 2))
        let size = CGSize(width: Self.size.width * factor, height: Self.size.height * factor)
        let found = AskPlace(for: size, beside: loop, in: room)
        return WindowPlace(x: 0, y: 0, width: found.rect.width, height: found.rect.height).at(found.rect.origin, in: room)
    }

    private var minimum: CGSize {
        CGSize(width: 280, height: model.turns.isEmpty ? 180 : 320)
    }

    private var floating: WindowPlace {
        var current = place ?? savedPlace ?? initialPlace
        if model.turns.isEmpty, !hasResized {
            current.height = firstHeight
        }
        current.height = max(current.height, minimum.height)
        return current
    }

    var body: some View {
        FloatingWindow(
            id: "ask", sizeLabel: L("Size of the Ask Panel"), dividerLabel: L("Room for the Ask Panel"),
            room: room, origin: origin, place: floating, minimum: minimum,
            dock: $dock, share: $share, isWriting: { document.tools.isWriting }, save: commit, stacked: stacked,
            limit: { AskPlace.dockShare($0, on: $1, in: room) }
        ) { frame in
            AskPanel(
                model: model, document: document, onHand: frame.onHand,
                windowOptions: .init(controls: frame.controls, size: frame.rect.size, fitQuestion: { height in
                    if !frame.isDocked && !frame.controls.expanded && !hasResized { firstHeight = height + WindowPlace.gripInset }
                })
            ) {
                document.asked = nil
            }
        }
        .onChange(of: room, initial: true) {
            if room.width != whole.width || room.height > whole.height { whole = room }
        }
    }

    private func commit(_ new: WindowPlace, resized: Bool) {
        if resized { hasResized = true }
        var place = new
        // Moving the compact prompt must not shrink the future answer.
        if model.turns.isEmpty, !hasResized {
            place.height = (self.place ?? savedPlace ?? initialPlace).height
        }
        self.place = place
        self.factor = min(max(Double(place.width / Self.size.width), 0.8), 2)
        let saved: [String: Any] = [
            "id": String(describing: model.id),
            "place": [place.x, place.y, place.width, place.height].map(Double.init),
        ]
        UserDefaults.standard.set(saved, forKey: Self.placeKey)
    }
}
