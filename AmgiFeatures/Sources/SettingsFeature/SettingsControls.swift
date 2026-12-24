//
//  SettingsControls.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 05.08.2026.
//

import SwiftUI
import Theme
import UI

/// A settings page: a system grouped list of `Section`s in the app's theme.
struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        List {
            Group { content() }
                .groupedRows()
        }
        .groupedPage()
    }
}

/// Steps a number and shows its current value beside the title.
struct SettingsStepperRow<Value: Strideable>: View {
    @Environment(\.palette) private var palette

    let title: String
    @Binding var value: Value
    let range: ClosedRange<Value>
    let step: Value.Stride
    let format: (Value) -> String

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer(minLength: AmgiSpacing.sm)
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
    }
}
