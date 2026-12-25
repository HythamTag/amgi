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
    private let onUndo: (() -> Void)?
    private let onDismiss: () -> Void

    @Environment(\.palette) private var palette

    /// - Parameter onUndo: offers to take back what the message reports.
    package init(feedback: String?, onUndo: (() -> Void)? = nil, onDismiss: @escaping () -> Void) {
        self.feedback = feedback
        self.onUndo = onUndo
        self.onDismiss = onDismiss
    }

    package var body: some View {
        if let feedback {
            HStack(spacing: AmgiSpacing.lg) {
                Button(action: onDismiss) {
                    Text(feedback)
                }
                .accessibilityHint(L("Dismisses this message"))
                if let onUndo {
                    Button(action: onUndo) {
                        Text("Undo", bundle: .module)
                            .underline()
                            .frame(minHeight: 28)
                            .contentShape(.rect)
                    }
                    .accessibilityIdentifier("toast.undo")
                }
            }
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.onAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(palette.accentFill, in: Capsule())
            .buttonStyle(.pressScale)
            .padding(.bottom, 24)
            .transition(AmgiMotion.slide(from: .bottom))
        }
    }
}
