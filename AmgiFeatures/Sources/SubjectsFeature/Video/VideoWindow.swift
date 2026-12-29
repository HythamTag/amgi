//
//  VideoWindow.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// How the video lies on the screen. All of it is remembered.
enum VideoLook {
    /// Beside the slides, and not in a small window.
    static let beside = "video.beside"
    static let share = "video.share"
    static let half = 0.55
    /// What was said, below the video.
    static let list = "video.showsList"
    static let letters = "video.letters"
    static let knows = "video.window.knows"
}

extension VideoPlace {
    private static let key = "video.place"

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        guard let numbers = defaults.array(forKey: key) as? [Double], numbers.count == 4 else { return Self() }
        return Self(x: numbers[0], y: numbers[1], width: numbers[2], list: numbers[3])
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set([x, y, width, list].map(Double.init), forKey: Self.key)
    }
}

/// The video in front of the slides. A finger moves it anywhere, its round
/// corner or two fingers change its size, and over the edge it hides. The sound
/// of a file goes on then.
struct VideoWindow: View {
    let video: LectureVideoModel
    /// Between the bar at the top and the pens.
    let room: CGSize
    let onCard: (LectureVideoModel.Moment) -> Void
    let onClose: () -> Void

    @State private var place = VideoPlace.saved()
    @State private var moved = CGSize.zero
    @State private var stretched: CGFloat = 1
    @GestureState private var pulled: CGSize?
    /// The edge that it hides behind. `true` is the left one.
    @State private var hidden: Bool?
    @AppStorage(VideoLook.list) private var wantsList = false
    @AppStorage(VideoLook.knows) private var knows = false
    @Environment(\.palette) private var palette

    private static let shape = RoundedRectangle(cornerRadius: AmgiRadius.control)

    /// Without a video there is more to read.
    private var showsList: Bool { wantsList || video.video == nil }

    var body: some View {
        let rect = rect
        ZStack(alignment: .topLeading) {
            VideoPanel(model: video, window: .init(width: rect.width, onHand: hand), onCard: onCard, onClose: onClose)
                .frame(width: rect.width, height: rect.height)
                .clipShape(Self.shape)
                .overlay { Self.shape.strokeBorder(palette.border, lineWidth: 1) }
                .amgiChromeShadow(Self.shape, radius: 18, y: 6, opacity: 0.22)
                .overlay(alignment: knobSide) { knob }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("video.panel")
                .offset(x: rect.minX, y: rect.minY)
                .accessibilityHidden(hidden != nil)
            if let hidden { tab(hidden, at: rect) } else if !knows, video.video != nil { hint(below: rect) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(AmgiMotion.standard, value: showsList)
        .animation(AmgiMotion.standard, value: room)
    }

    // MARK: Where it is

    private var rect: CGRect {
        var now = place
        if let pulled { now = place.resized(by: pulled, at: place.corner, in: room, showsList: showsList) }
        if stretched != 1 { now = place.scaled(by: stretched, in: room, showsList: showsList) }
        var rect = now.rect(in: room, showsList: showsList)
        let lowest = max(room.height - VideoPlace.margin - rect.height, VideoPlace.margin)
        rect.origin.x += moved.width
        rect.origin.y = min(max(rect.minY + moved.height, VideoPlace.margin), lowest)
        if let hidden { rect.origin.x = hidden ? -rect.width - VideoPlace.margin : room.width + VideoPlace.margin }
        return rect
    }

    private func hand(_ hand: WindowHand) {
        switch hand {
        case .move(let way, isDone: false): moved = way
        case .scale(let factor, isDone: false): stretched = factor
        case .move(let way, isDone: true):
            var new = place.moved(by: way, in: room, showsList: showsList)
            let edge = place.hides(after: way, in: room, showsList: showsList)
            if let edge { new.x = edge ? 0 : 1 }
            settle(new, hidden: edge)
        case .scale(let factor, isDone: true): settle(place.scaled(by: factor, in: room, showsList: showsList))
        }
    }

    private func settle(_ new: VideoPlace, hidden edge: Bool? = nil) {
        withAnimation(AmgiMotion.standard) {
            place = new.settled(in: room, showsList: showsList)
            moved = .zero
            stretched = 1
            hidden = edge
        }
        // The sites want their videos to be seen, and not only heard.
        if edge != nil, video.web != nil { video.pause() }
        place.save()
        knows = true
    }

    // MARK: Its size

    private var knobSide: Alignment {
        let corner = place.corner
        return Alignment(horizontal: corner.isLeft ? .leading : .trailing, vertical: corner.isTop ? .top : .bottom)
    }

    /// At the corner that lies away from the edge.
    private var knob: some View {
        // Nothing may lie in front of the page of a link, not even its corner.
        let corner = place.corner, away: CGFloat = video.web == nil ? 26 : 40
        return Image(systemName: "arrow.up.left.and.arrow.down.right")
            .rotationEffect(.degrees(corner.isLeft == corner.isTop ? 0 : 90))
            .amgiFont(.captionBold)
            .foregroundStyle(palette.accent)
            .frame(width: 28, height: 28)
            .background(palette.surface, in: .circle)
            .overlay { Circle().strokeBorder(palette.border, lineWidth: 1) }
            .frame(width: 48, height: 48)
            .contentShape(.circle)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($pulled) { value, pulled, _ in pulled = value.translation }
                    .onEnded { settle(place.resized(by: $0.translation, at: corner, in: room, showsList: showsList)) }
            )
            .accessibilityElement()
            .accessibilityLabel(L("Size of the Video"))
            .accessibilityValue(Text(verbatim: "\(Int(place.width))"))
            .accessibilityAdjustableAction { settle(place.scaled(by: $0 == .increment ? 1.2 : 1 / 1.2, in: room, showsList: showsList)) }
            .accessibilityIdentifier("video.size")
            .offset(x: corner.isLeft ? -away : away, y: corner.isTop ? -away : away)
    }

    // MARK: Out of the way

    private func tab(_ isLeft: Bool, at rect: CGRect) -> some View {
        let shape = RoundedRectangle(cornerRadius: AmgiRadius.small)
        return Button {
            withAnimation(AmgiMotion.standard) { hidden = nil }
        } label: {
            VStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "play.rectangle.fill")
                Image(systemName: isLeft ? "chevron.right" : "chevron.left")
            }
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.accent)
            .frame(width: 44, height: 88)
            .background(palette.surface, in: shape)
            .overlay { shape.strokeBorder(palette.border, lineWidth: 1) }
            .amgiChromeShadow(shape, radius: 10, y: 3, opacity: 0.16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Show the Video"))
        .accessibilityIdentifier("video.shown")
        .offset(x: isLeft ? AmgiSpacing.xs : room.width - 44 - AmgiSpacing.xs, y: min(max(rect.midY - 44, VideoPlace.margin), max(room.height - 100, 0)))
        .transition(.opacity)
    }

    /// Only until someone has moved it.
    private func hint(below rect: CGRect) -> some View {
        Text("Drag it anywhere. The round corner changes its size.", bundle: .module)
            .amgiFont(.captionBold)
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.sm)
            .amgiMaterial(.regular, in: .capsule)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityIdentifier("video.hint")
            .offset(x: rect.minX, y: rect.maxY + 60 < room.height ? rect.maxY + AmgiSpacing.xl : max(rect.minY - 48, 0))
    }
}
