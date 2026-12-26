//
//  BookCover.swift
//  SubjectsFeature
//

import CoreGraphics
package import SwiftUI
package import Theme
import UI

/// A folder as a book on a shelf: its colour, its name and its own lines.
struct BookCover: View {
    static let width: CGFloat = 158
    static let height: CGFloat = 204

    let name: String
    let tint: FolderTint
    /// Instead of the lines, for what is not a folder.
    var symbol: String?

    /// Round at the open side, nearly straight at the back.
    private let shape = UnevenRoundedRectangle(
        topLeadingRadius: 5, bottomLeadingRadius: 5, bottomTrailingRadius: 12, topTrailingRadius: 12, style: .continuous
    )

    var body: some View {
        ZStack(alignment: .topLeading) {
            tint.cover
            if let symbol {
                Image(systemName: symbol)
                    .amgiFont(.displayHero)
                    .foregroundStyle(BookLook.print.opacity(0.6))
                    .padding(.bottom, AmgiSpacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            } else {
                // The lines end where the name begins.
                CoverArt(kind: .init(name))
                    .mask {
                        LinearGradient(
                            stops: [.init(color: .clear, location: 0.3), .init(color: .black, location: 0.62)], startPoint: .top, endPoint: .bottom
                        )
                    }
            }
            BookLook.spine.frame(width: 12)
            Text(name)
                .amgiFont(.coverTitle)
                .foregroundStyle(BookLook.print)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .minimumScaleFactor(0.7)
                .padding(.leading, AmgiSpacing.xl)
                .padding(.trailing, AmgiSpacing.md)
                .padding(.top, AmgiSpacing.cardInset)
        }
        .frame(width: Self.width, height: Self.height)
        .clipShape(shape)
        .amgiChromeShadow(shape, radius: 12, y: 8, opacity: 0.22)
        .contentShape(shape)
    }
}

/// The same book, very small, before the name of a folder.
package struct FolderMark: View {
    private let tint: FolderTint
    private let height: CGFloat

    package init(tint: FolderTint, height: CGFloat = 21) {
        self.tint = tint
        self.height = height
    }

    package var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: height * 0.09, bottomLeadingRadius: height * 0.09,
            bottomTrailingRadius: height * 0.2, topTrailingRadius: height * 0.2, style: .continuous
        )
        ZStack(alignment: .leading) {
            tint.cover
            BookLook.spine.frame(width: height * 0.18)
        }
        .frame(width: height * 0.76, height: height)
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}
