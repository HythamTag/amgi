//
//  AskAgainMenu.swift
//  AppShared
//

package import SwiftUI
import Theme

/// When a card comes back. The usual days are one tap away.
package struct AskAgainMenu: View {
    private let onDays: (Int) -> Void
    private let onOther: () -> Void

    /// - Parameters:
    ///   - onDays: how many days from now.
    ///   - onOther: for a day of the calendar.
    package init(onDays: @escaping (Int) -> Void, onOther: @escaping () -> Void) {
        self.onDays = onDays
        self.onOther = onOther
    }

    package var body: some View {
        Menu(L("Ask Me Again"), systemImage: "calendar.badge.clock") {
            Button(L("Today")) { onDays(0) }
            Button(L("Tomorrow")) { onDays(1) }
            Button(L("In 3 Days")) { onDays(3) }
            Button(L("In a Week")) { onDays(7) }
            Button(L("Other Day…"), action: onOther)
        }
    }
}
