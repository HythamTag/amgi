//
//  FeedbackToast.swift
//  AppShared
//
//  Created by Vladimir Gusev on 16.05.2026.
//

package import SwiftUI
import Theme

package struct FeedbackToast: View {
    private let feedback: String?
    private let onDismiss: () -> Void

    @Environment(\.palette) private var palette

    package init(feedback: String?, onDismiss: @escaping () -> Void) {
        self.feedback = feedback
        self.onDismiss = onDismiss
    }

    package var body: some View {
        if let feedback {
            Button(action: onDismiss) {
                Text(feedback)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(palette.accent, in: Capsule())
            }
            .buttonStyle(.pressScale)
            .accessibilityHint(L("Dismisses this message"))
            .padding(.bottom, 24)
            .transition(AmgiMotion.slide(from: .bottom))
        }
    }
}
