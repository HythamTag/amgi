//
//  ChangeDateSheet.swift
//  AppShared
//

import AppCore
import Foundation
package import SwiftUI
import Theme
import UI

/// A new date for one or more cards, as the engine wants it.
struct DateChange: Equatable {
    /// 0 is today.
    var days: Int
    /// Over how many days the cards are spread, from `days` on.
    var spread = 1
    /// The breaks after this one start again from its length.
    var startsNewRhythm = false

    var text: String {
        let range = spread > 1 ? "\(days)-\(days + spread - 1)" : "\(days)"
        return startsNewRhythm ? range + "!" : range
    }
}

/// Asks when cards come back. One sheet for the card list and for study.
package struct ChangeDateSheet: View {
    private let count: Int
    private let onChoose: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var date = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var spread = 1
    @State private var startsNewRhythm = false

    /// - Parameters:
    ///   - count: how many cards change.
    ///   - onChoose: gets the days in the words of the engine.
    package init(count: Int, onChoose: @escaping (String) -> Void) {
        self.count = count
        self.onChoose = onChoose
    }

    private var days: Int { max(0, Calendar.current.days(from: .now, to: date)) }

    package var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        ScrollView(.horizontal) {
                            HStack(spacing: AmgiSpacing.sm) {
                                choice(L("Today"), 0)
                                choice(L("Tomorrow"), 1)
                                choice(L("In 3 Days"), 3)
                                choice(L("In a Week"), 7)
                                choice(L("In a Month"), 30)
                            }
                        }
                        .scrollIndicators(.hidden)
                        DatePicker(L("Day"), selection: $date, in: Date.now..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                    if count > 1 {
                        Section {
                            Stepper(
                                spread == 1 ? L("All on one day") : L("Spread over \(spread) days"),
                                value: $spread, in: 1...30
                            )
                        } footer: {
                            Text("Spread many cards, so that no day is too full.", bundle: .module)
                        }
                    }
                    Section {
                        Toggle(L("New Rhythm"), isOn: $startsNewRhythm)
                    } footer: {
                        Text("On: the breaks after this one start again from this length. Off: only this one date changes.", bundle: .module)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("When Should It Come Back?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Change")) {
                        onChoose(DateChange(days: days, spread: spread, startsNewRhythm: startsNewRhythm).text)
                        dismiss()
                    }
                    .accessibilityIdentifier("date.change")
                }
            }
        }
    }

    private func choice(_ title: String, _ offset: Int) -> some View {
        let isOn = days == offset
        return Button {
            date = Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now
        } label: {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(isOn ? palette.onAccent : palette.textPrimary)
                .padding(.horizontal, AmgiSpacing.md)
                .frame(minHeight: 44)
                .background(isOn ? palette.accentFill : palette.surface, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
