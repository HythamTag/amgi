//
//  NumberRow.swift
//  UI
//

public import SwiftUI
import Theme

/// A whole number to type, with a stepper for small changes.
public struct NumberRow: View {
    private let title: String
    @Binding private var value: Int32
    private let range: ClosedRange<Int32>
    private let unit: String?

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .body) private var width = 72.0

    public init(title: String, value: Binding<Int32>, range: ClosedRange<Int32>, unit: String? = nil) {
        self.title = title
        _value = value
        self.range = range
        self.unit = unit
    }

    public var body: some View {
        LabeledContent(title) {
            HStack(spacing: AmgiSpacing.sm) {
                TextField(title, text: text)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .labelsHidden()
                    // A field takes all the room it gets, and then a long title
                    // pushes it into a second line.
                    .frame(maxWidth: width)
                if let unit { Text(unit) }
                Stepper(title, value: $value, in: range)
                    .labelsHidden()
            }
        }
    }

    /// Text instead of a formatted value: the latter arrives only when the
    /// field loses focus, which is too late for a tap on Save. The lower bound
    /// has to wait for saving, or "3" could not be deleted to type "5".
    private var text: Binding<String> {
        Binding {
            String(value)
        } set: {
            value = min(Int32($0.filter(\.isWholeNumber).suffix(6)) ?? 0, range.upperBound)
        }
    }
}
