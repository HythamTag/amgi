//
//  VideoWindow.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// How the video looks. All of it is remembered.
enum VideoLook {
    /// Of the slides, when the video lies at an edge.
    static let share = "video.share"
    static let half = 0.55
    /// What was said and the pages, below the video or beside it.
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

/// The video. As a small window a finger moves it anywhere, and its round
/// corner or two fingers change its size. Pushed over an edge it stays there,
/// and the slides make room. It is the same view all the time, so it goes on
/// playing.
struct VideoWindow: View {
    let video: LectureVideoModel
    /// Between the bar at the top and the pens, for the small window.
    let room: CGSize
    /// With the pens, for a place at an edge.
    let whole: CGSize
    /// Its own corner on the screen.
    let origin: CGPoint
    /// So much of it the keyboard covers.
    let keys: CGFloat
    /// On an iPhone there is only this place.
    let fixed: VideoDock?
    @Binding var isHidden: Bool
    let onCard: (LectureVideoModel.Moment) -> Void
    let onClose: () -> Void

    @State private var place = VideoPlace.saved()
    /// The small window in a hand, also where it does not fit.
    private struct Carried {
        var rect: CGRect, finger: CGPoint
    }

    @State private var carried: Carried?
    @State private var stretched: CGFloat = 1
    @GestureState private var pulled: CGSize?
    @AppStorage(VideoDock.key) private var chosen = VideoDock.window
    @AppStorage(VideoLook.share) private var share = VideoLook.half
    @AppStorage(VideoLook.list) private var wantsList = false
    @AppStorage(VideoLook.knows) private var knows = false
    @Environment(\.palette) private var palette

    private var dock: VideoDock { fixed ?? chosen }
    /// Without a video there is more to read.
    private var showsList: Bool { wantsList || video.video == nil }
    /// In a hand it is a small window, wherever it comes from.
    private var isDocked: Bool { dock != .window && carried == nil }
    /// Where it lies down when the hand lets go.
    private var target: VideoDock? { carried.flatMap { VideoPlace.dock(of: $0.rect, finger: $0.finger, in: room) } }

    /// What moves softly. What follows a finger does not.
    private struct Calm: Equatable {
        var dock: VideoDock, place: VideoPlace, isCarried: Bool, isHidden: Bool, showsList: Bool, room: CGSize, share: Double, target: VideoDock?
    }

    var body: some View {
        let area = rect
        ZStack(alignment: .topLeading) {
            if let target { landing(target) }
            panel(at: area)
            if isHidden {
                tab(at: area)
            } else if isDocked {
                handle(at: area)
            } else if !knows, carried == nil, video.video != nil {
                hint(below: area)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(AmgiMotion.standard, value: calm)
    }

    private var calm: Calm {
        Calm(
            dock: dock, place: place, isCarried: carried != nil, isHidden: isHidden, showsList: showsList, room: room, share: share, target: target
        )
    }

    /// Always the same view, wherever it lies.
    private func panel(at area: CGRect) -> some View {
        let shape = RoundedRectangle(cornerRadius: isDocked ? 0 : AmgiRadius.control)
        return VideoPanel(model: video, window: window(at: area), onCard: onCard, onClose: onClose)
            .frame(width: area.width, height: area.height)
            .clipShape(shape)
            .overlay { shape.strokeBorder(palette.border, lineWidth: isDocked ? 0.5 : 1).allowsHitTesting(false) }
            .amgiChromeShadow(shape, radius: 18, y: 6, opacity: isDocked ? 0 : 0.22)
            .overlay(alignment: knobSide) { if !isDocked, carried == nil { knob } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("video.panel")
            .offset(x: area.minX, y: area.minY)
            .accessibilityHidden(isHidden)
    }

    private func window(at area: CGRect) -> VideoPanel.Window {
        let isWide = isDocked && showsList && area.width > area.height * 1.5
        guard fixed == nil else { return VideoPanel.Window(width: area.width, isDocked: isDocked, isWide: isWide, onHand: nil, onHide: nil) }
        return VideoPanel.Window(width: area.width, isDocked: isDocked, isWide: isWide, onHand: { hand($0) }, onHide: { hide() })
    }

    // MARK: Where it is

    private var rect: CGRect {
        var rect: CGRect
        if let carried {
            rect = carried.rect
            // Its bar stays in sight, below the one of the app.
            rect.origin.y = min(max(rect.minY, VideoPlace.margin), max(room.height - VideoPlace.header, VideoPlace.margin))
        } else if dock != .window {
            rect = dock.rect(of: share, in: whole, isBare: !showsList)
            if dock.isAcross {
                rect.size.height = max(rect.height - keys, 0)
            } else if dock == .bottom, video.isSearching {
                rect.origin.y = max(rect.minY - keys, 0)
            }
        } else {
            var now = place
            if let pulled { now = place.resized(by: pulled, at: place.corner, in: room, showsList: showsList) }
            if stretched != 1 { now = place.scaled(by: stretched, in: room, showsList: showsList) }
            rect = now.rect(in: room, showsList: showsList)
        }
        if isHidden { rect.origin.x = hidesLeft ? -rect.width - VideoPlace.margin : whole.width + VideoPlace.margin }
        return rect
    }

    private func hand(_ hand: WindowHand) {
        switch hand {
        case .move(let way, let finger, isDone: false): carried = pushed(by: way, finger)
        case .move(let way, let finger, isDone: true):
            let end = pushed(by: way, finger)
            carried = nil
            guard let end else { return }
            let edge = VideoPlace.dock(of: end.rect, finger: end.finger, in: room)
            if edge == nil { settle(place.at(end.rect.origin, in: room, showsList: showsList)) }
            chosen = edge ?? .window
            knows = true
        case .scale(let factor, isDone: false): if dock == .window { stretched = factor }
        case .scale(let factor, isDone: true):
            stretched = 1
            if dock == .window { settle(place.scaled(by: factor, in: room, showsList: showsList)) }
        }
    }

    /// The small window where the hand has it. From an edge it comes to the
    /// finger, but not when that only slipped.
    private func pushed(by way: CGSize, _ finger: CGPoint) -> Carried? {
        let finger = CGPoint(x: finger.x - origin.x, y: finger.y - origin.y)
        guard dock != .window else {
            return Carried(rect: place.rect(in: room, showsList: showsList).offsetBy(dx: way.width, dy: way.height), finger: finger)
        }
        guard carried != nil || hypot(way.width, way.height) > 24 else { return nil }
        let size = place.size(in: room, showsList: showsList)
        return Carried(rect: CGRect(origin: CGPoint(x: finger.x - size.width / 2, y: finger.y - VideoPlace.header / 2), size: size), finger: finger)
    }

    private func settle(_ new: VideoPlace) {
        place = new.settled(in: room, showsList: showsList)
        place.save()
        knows = true
    }

    /// The slides make room there.
    private func landing(_ dock: VideoDock) -> some View {
        let rect = dock.rect(of: share, in: whole, isBare: !showsList).insetBy(dx: 6, dy: 6), shape = RoundedRectangle(cornerRadius: AmgiRadius.control)
        return shape.fill(palette.accent.opacity(0.16))
            .overlay { shape.strokeBorder(palette.accent, lineWidth: 2) }
            .frame(width: max(rect.width, 0), height: max(rect.height, 0))
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
            .transition(.opacity)
    }

    private func handle(at rect: CGRect) -> some View {
        SplitHandle(
            size: whole, isWide: dock.isAcross, place: dock.line(of: rect), share: FileShare.near(share), name: L("Room for the Video"), id: "video.handle",
            settled: { dock.line(of: dock.rect(of: dock.share(at: $0, in: whole), in: whole, isBare: !showsList)) },
            onMove: { share = dock.share(at: $0, in: whole) }
        )
        .frame(width: whole.width, height: whole.height)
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

    /// Behind the edge that is closer.
    private var hidesLeft: Bool { dock == .left || (dock == .window && place.x < 0.5) }

    private func hide() {
        isHidden = true
        // The sites want their videos to be seen, and not only heard.
        if video.web != nil { video.pause() }
    }

    private func tab(at rect: CGRect) -> some View {
        let shape = RoundedRectangle(cornerRadius: AmgiRadius.small), isLeft = hidesLeft
        return Button { isHidden = false } label: {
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
        .offset(x: isLeft ? AmgiSpacing.xs : whole.width - 44 - AmgiSpacing.xs, y: min(max(rect.midY - 44, VideoPlace.margin), max(room.height - 100, 0)))
        .transition(.opacity)
    }

    /// Only until someone has moved it.
    private func hint(below rect: CGRect) -> some View {
        Text("Drag it anywhere, or push it over an edge. The round corner changes its size.", bundle: .module)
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
