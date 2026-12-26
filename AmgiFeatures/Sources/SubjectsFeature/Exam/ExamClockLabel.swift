//
//  ExamClockLabel.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme

/// The time that is left, with a button to stand still for a moment.
struct ExamClockLabel: View {
    let run: ExamRun
    let onPause: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { moment in
            let left = run.clock.left(at: moment.date), shown = left ?? run.clock.used(at: moment.date)
            Button(action: onPause) {
                HStack(spacing: AmgiSpacing.sm) {
                    Image(systemName: left == nil ? "stopwatch" : "clock")
                    Text(ExamClock.text(shown)).monospacedDigit()
                    Image(systemName: "pause.fill").imageScale(.small)
                }
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(left.map { $0 < 300 } ?? false ? palette.warning : palette.textPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(left == nil ? L("Time so far") : L("Time left"))
            .accessibilityValue(ExamClock.text(shown))
            .accessibilityHint(L("Takes a break"))
            .accessibilityAction(.default, onPause)
        }
    }
}

/// Covers the exam during a break: the clock stands still, so nobody reads on.
struct ExamBreak: View {
    let onGoOn: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        ContentUnavailableView {
            Label(L("Break"), systemImage: "pause.circle")
        } description: {
            Text("The clock stands still. Your writing is saved.", bundle: .module)
        } actions: {
            Button(L("Go On"), action: onGoOn)
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("exam.goOn")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background)
    }
}

extension View {
    /// Runs the clock of an exam: it stops with the app, asks once when the
    /// time is over, and saves now and then.
    func examClock(_ run: ExamRun, tools: WritingTools, isPaused: Binding<Bool>, onHandIn: @escaping () -> Void) -> some View {
        modifier(ExamClockKeeper(run: run, tools: tools, isPaused: isPaused, onHandIn: onHandIn))
    }
}

private struct ExamClockKeeper: ViewModifier {
    let run: ExamRun
    let tools: WritingTools
    @Binding var isPaused: Bool
    let onHandIn: () -> Void

    @State private var isOver = false
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { if !isPaused { run.goOn() } }
            .onDisappear { run.pause() }
            .onChange(of: isPaused) { _, pauses in
                if pauses { run.pause() } else { run.goOn() }
                tools.setInUse(!pauses)
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: run.pause()
                case .active: if !isPaused { run.goOn() }
                default: break
                }
            }
            .task(id: run.clock.end) {
                guard let end = run.clock.end else { return isOver = isOverNow }
                try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)))
                if !Task.isCancelled { isOver = isOverNow }
            }
            .task(id: isPaused) {
                while !isPaused, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(20))
                    if !Task.isCancelled, !run.isHandedIn { run.save() }
                }
            }
            .alert(L("The time is over"), isPresented: $isOver) {
                Button(L("Hand In"), action: onHandIn)
                Button(L("Go On Writing"), role: .cancel) { run.writeOnAfterTime() }
            } message: {
                Text("In the real exam you would have to stop now.", bundle: .module)
            }
    }

    private var isOverNow: Bool { !run.isHandedIn && !run.goesOn && (run.clock.left().map { $0 <= 0 } ?? false) }
}
