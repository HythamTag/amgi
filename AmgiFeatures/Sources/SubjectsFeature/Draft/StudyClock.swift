//
//  StudyClock.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// A clock beside the pages: how long someone works, or how much time is left.
struct StudyClock: View {
    @Binding var clock: ExamClock?

    /// How many times the time was over.
    @State private var rings = 0
    @Environment(\.palette) private var palette

    private static let minutes = [10, 25, 45, 60]

    var body: some View {
        if let clock {
            HStack(spacing: 0) {
                Menu {
                    Section(L("Count Down From")) {
                        ForEach(Self.minutes, id: \.self) { minutes in
                            Button(L("\(minutes) min")) { start(TimeInterval(minutes * 60)) }
                        }
                    }
                    Button(clock.limit == nil ? L("Start Again at 0") : L("Count Up From 0"), systemImage: "stopwatch") { start(nil) }
                    Button(L("Close the Clock"), systemImage: "xmark") { self.clock = nil }
                        .accessibilityIdentifier("clock.close")
                } label: {
                    TimelineView(.periodic(from: .now, by: 1)) { moment in time(clock, at: moment.date) }
                }
                .accessibilityLabel(clock.limit == nil ? L("Time so far") : L("Time left"))
                .accessibilityIdentifier("clock.menu")
                Button(clock.isRunning ? L("Pause") : L("Go On"), systemImage: clock.isRunning ? "pause.fill" : "play.fill") {
                    if clock.isRunning { self.clock?.pause() } else { self.clock?.start() }
                }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("clock.pause")
            }
            .foregroundStyle(palette.textPrimary)
            .amgiMaterial(.regular, in: .capsule)
            .padding(AmgiSpacing.md)
            .sensoryFeedback(.success, trigger: rings)
            .task(id: clock.end) {
                guard let end = clock.end else { return }
                try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)))
                if !Task.isCancelled { rings += 1 }
            }
        }
    }

    private func start(_ limit: TimeInterval?) {
        var new = ExamClock(limit: limit)
        new.start()
        clock = new
    }

    private func time(_ clock: ExamClock, at now: Date) -> some View {
        let left = clock.left(at: now)
        return HStack(spacing: AmgiSpacing.sm) {
            Image(systemName: left == nil ? "stopwatch" : "clock")
            Text(verbatim: ExamClock.text(left ?? clock.used(at: now))).monospacedDigit()
        }
        .amgiFont(.bodyEmphasis)
        .foregroundStyle(left.map { $0 <= 0 } ?? false ? palette.warning : palette.textPrimary)
        .padding(.leading, AmgiSpacing.lg)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
