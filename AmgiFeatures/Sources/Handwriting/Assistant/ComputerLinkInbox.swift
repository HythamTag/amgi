//
//  ComputerLinkInbox.swift
//  Handwriting
//

package import Observation

/// Holds the link of a helper that someone opened, until a page can ask about
/// it. The page that connects a computer shows it itself: no other sheet can
/// come up over the settings.
@Observable @MainActor
package final class ComputerLinkInbox {
    package static let shared = ComputerLinkInbox()

    package var link: ComputerLink?
    package internal(set) var isWatched = false
}
