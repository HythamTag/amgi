//
//  PageTitles.swift
//  Theme
//

#if os(iOS)
public import UIKit

/// The big titles of the pages in the letters of a book, as on Home.
public enum PageTitles {
    @MainActor
    public static func setUp() {
        let system = UIFont.systemFont(ofSize: AmgiFont.displayHero.size, weight: .semibold)
        let serif = system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 0) } ?? system
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: serif)]
    }
}
#endif
