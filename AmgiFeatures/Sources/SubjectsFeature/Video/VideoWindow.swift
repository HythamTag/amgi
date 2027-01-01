//
//  VideoWindow.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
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
    static let captions = "video.showsCaptions"
    static let transcriptOnRight = "video.transcriptOnRight"
    static let letters = "video.letters"
    static let knows = "video.window.knows"
}

extension VideoPlace {
    private static let key = "video.place"

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        guard let numbers = defaults.array(forKey: key) as? [Double], numbers.count == 4 else { return Self() }
        var place = Self(x: numbers[0], y: numbers[1], width: numbers[2], list: numbers[3])
        if let heights = defaults.array(forKey: key + ".heights") as? [Double], heights.count == 2 {
            place.pictureHeight = heights[0] > 0 ? heights[0] : nil
            place.transcriptHeight = heights[1] > 0 ? heights[1] : nil
        }
        return place
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set([x, y, width, list].map(Double.init), forKey: Self.key)
        defaults.set([pictureHeight ?? 0, transcriptHeight ?? 0].map(Double.init), forKey: Self.key + ".heights")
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
    let columnHeight: CGFloat?
    let captionHeight: CGFloat
    @Binding var showsCaptions: Bool
    @Binding var isHidden: Bool
    let onCard: (LectureVideoModel.Moment) -> Void
    let onClose: () -> Void

    @State private var place = VideoPlace.saved()
    @AppStorage(VideoDock.key) private var chosen = VideoDock.window
    @AppStorage(VideoLook.share) private var share = VideoLook.half
    @AppStorage(VideoLook.list) private var wantsList = false
    @AppStorage(VideoLook.transcriptOnRight) private var transcriptOnRight = true
    @AppStorage(VideoLook.knows) private var knows = false
    @Environment(\.palette) private var palette

    private var dock: VideoDock { fixed ?? chosen }
    /// Without a video there is more to read.
    private var showsList: Bool { wantsList || video.video == nil }
    private var floating: WindowPlace {
        place.window(in: room, showsList: showsList, captionHeight: captionHeight)
    }

    private var minimum: CGSize {
        VideoPlace.minimum(showsList: showsList, captionHeight: captionHeight)
    }

    var body: some View {
        FloatingWindow(
            id: "video", sizeLabel: L("Size of the Video"), dividerLabel: L("Room for the Video"),
            room: room, origin: origin, place: floating, minimum: minimum, dock: $chosen, share: $share,
            isWriting: { video.document.tools.isWriting }, save: settle, fullSize: whole, fixed: fixed,
            hiddenX: isHidden ? (hidesLeft ? -whole.width - VideoPlace.margin : whole.width + VideoPlace.margin) : nil,
            dockRect: docked
        ) { frame in
            let height = min(captionHeight, max(0, frame.rect.height - VideoPlace.header))
            VideoPanel(
                model: video, window: window(frame), captionHeight: height,
                showsCaptions: $showsCaptions, onCard: onCard, onClose: onClose
            )
        }
        .overlay(alignment: .topLeading) {
            if isHidden {
                tab(at: dock == .window ? floating.rect(in: room) : docked(dock, share))
            } else if !knows, dock == .window, video.video != nil {
                hint(below: floating.rect(in: room))
            }
        }
    }

    private func window(_ frame: WindowFrame) -> VideoPanel.Window {
        let width = frame.rect.width
        let isWide = transcriptOnRight && showsList && width >= 540
        return VideoPanel.Window(
            width: width, isDocked: frame.isDocked, isWide: isWide,
            onHand: fixed == nil ? frame.onHand : nil, onHide: fixed == nil ? { hide() } : nil, controls: frame.controls
        )
    }

    private func docked(_ edge: VideoDock, _ share: Double) -> CGRect {
        var rect = edge.rect(of: share, in: whole, isBare: !showsList, captionHeight: captionHeight)
        if edge.isAcross {
            rect.size.height = columnHeight ?? max(rect.height - keys, 0)
        } else if edge == .bottom, video.isSearching {
            rect.origin.y = max(rect.minY - keys, 0)
        }
        return rect
    }

    private func settle(_ new: WindowPlace, resized: Bool) {
        place.x = new.x
        place.y = new.y
        if resized {
            place.width = new.width
            let height = max(0, new.height - captionHeight)
            if showsList { place.transcriptHeight = height } else { place.pictureHeight = height }
        }
        place.save()
        knows = true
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
