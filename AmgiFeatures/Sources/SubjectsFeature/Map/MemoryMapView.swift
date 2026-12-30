//
//  MemoryMapView.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme
import UI

/// First empty paper, then the own map beside the real one.
struct MemoryMapView: View {
    @Bindable var memory: MemoryMap
    /// Called at the end, with the boxes to ask for, or `nil`.
    let onClose: (MapTest?) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if let comparison = memory.comparison {
                    MemoryMapCheck(memory: memory, comparison: comparison, onClose: close)
                } else {
                    MemoryMapDrawing(memory: memory) { close(nil) }
                }
            }
            .navigationTitle(L("“\(memory.name)” From Memory"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .subjectError(Binding(get: { memory.mine.saveError ?? memory.error }, set: { _ in (memory.mine.saveError, memory.error) = (nil, nil) }))
    }

    private func close(_ test: MapTest?) {
        memory.close()
        onClose(test)
    }
}

private struct MemoryMapDrawing: View {
    let memory: MemoryMap
    let onClose: () -> Void

    @State private var actions: DocumentActions
    @State private var message: DocumentMessage
    @State private var asksToStartAgain = false
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    init(memory: MemoryMap, onClose: @escaping () -> Void) {
        self.memory = memory
        self.onClose = onClose
        let message = DocumentMessage()
        _message = State(initialValue: message)
        _actions = State(initialValue: DocumentActions(memory.mine, message: message) { _ in })
    }

    private var model: DocumentModel { memory.mine }

    var body: some View {
        DocumentPane(model: model, actions: actions, isRoomy: true, onStudy: nil) {}
            .pageColour(of: model)
            .ignoresSafeArea(edges: .bottom)
            .askWindow(for: [model], tools: model.tools) { space in
                CGSize(width: space.size.width, height: max(space.size.height - (model.hasPens ? model.tools.room : 0), 0))
            }
            .overlay(alignment: .bottom) { if model.hasPens { pens } }
            .says(message, about: [model], above: max(model.tools.room, 88))
            .animation(AmgiMotion.standard, value: model.hasPens)
            .disabled(memory.isReading)
            .overlay { if memory.isReading { reading } }
            .background(palette.background)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Close"), systemImage: "xmark", action: onClose)
                        .labelStyle(.iconOnly)
                        .accessibilityHint(L("You can go on another day"))
                        .accessibilityIdentifier("memory.close")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(L("Empty Paper"), systemImage: "arrow.counterclockwise") { asksToStartAgain = true }
                        .disabled(memory.isEmpty || memory.isReading)
                        .confirmationDialog(L("Start again with empty paper?"), isPresented: $asksToStartAgain, titleVisibility: .visible) {
                            Button(L("Start Again"), role: .destructive) { memory.startAgain() }
                        } message: {
                            Text("What you drew here is gone then. The real map stays as it is.", bundle: .module)
                        }
                    Button(L("Compare")) { Task { await memory.compare() } }
                        .disabled(memory.isEmpty || memory.isReading)
                        .accessibilityIdentifier("memory.compare")
                }
            }
            .onChange(of: scenePhase) { _, phase in if phase != .active { model.save() } }
    }

    private var pens: some View {
        PenBar(tools: model.tools, onUndo: model.undo, onRedo: model.redo, new: {
            Button(L("New Box"), systemImage: "plus.rectangle") { model.map?.addChild() }
                .accessibilityIdentifier("map.new")
        }, more: {})
        .padding(.bottom, AmgiSpacing.sm)
        .transition(AmgiMotion.slide(from: .bottom))
    }

    private var reading: some View {
        HStack(spacing: AmgiSpacing.md) {
            ProgressView()
            Text("Reading what you wrote…", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
        }
        .padding(AmgiSpacing.xl)
        .paperBar(in: .capsule)
    }
}

private struct MemoryMapCheck: View {
    private enum Next { case done, again, test }

    let memory: MemoryMap
    let comparison: MapComparison
    let onClose: (MapTest?) -> Void

    @State private var showsList = false
    /// Waits for the answer whether the drawing is kept.
    @State private var next: Next?
    @Environment(\.palette) private var palette

    private var known: Int { comparison.found.count }

    var body: some View {
        BothSides(first: L("From Memory"), second: L("The Real Map"), title: comparison.missing.isEmpty ? nil : L("The real map: what was missing stands out")) {
            SlidePages(model: memory.mine)
        } right: {
            if let real = memory.real { SlidePages(model: real) }
        }
        .background(palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done")) { go(.done) }.accessibilityIdentifier("memory.done")
            }
        }
        // Three buttons lead here, so it belongs to none of them.
        .alert(
            L("Keep what you drew?"), isPresented: Binding(get: { next != nil }, set: { if !$0 { next = nil } }), presenting: next
        ) { next in
            Button(L("Keep It as a Map")) {
                memory.keep()
                if memory.isKept { finish(next) }
            }
            .accessibilityIdentifier("memory.keep")
            Button(L("Don't Keep It"), role: .destructive) { finish(next) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("The real map stays as it is.", bundle: .module)
        }
    }

    // MARK: Result

    private var bar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.xl) {
                result.frame(minWidth: 220, maxWidth: 320)
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                result
                HStack(spacing: AmgiSpacing.md) { buttons }
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                result
                buttons
            }
        }
        .padding(.horizontal, AmgiSpacing.xl)
        .padding(.vertical, AmgiSpacing.md)
        .frame(maxWidth: .infinity)
        .background(palette.surface)
        .overlay(alignment: .top) { Divider() }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("\(known) of \(comparison.asked.count) boxes remembered", bundle: .module)
                .amgiFont(.bodyEmphasis, .monospacedDigits)
                .foregroundStyle(palette.textPrimary)
                .accessibilityIdentifier("memory.result")
            ProgressView(value: Double(known), total: Double(max(comparison.asked.count, 1)))
                .tint(palette.positive)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button(L("Show the List")) { showsList = true }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("memory.list")
            .popover(isPresented: $showsList) { MemoryMapList(memory: memory, comparison: comparison) }
        Button(L("Draw It Again")) { go(.again) }
            .buttonStyle(.bordered)
        if memory.test != nil {
            Button(L("Test the Missing Ones")) { go(.test) }
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("memory.test")
        }
    }

    // MARK: Afterwards

    private func go(_ next: Next) {
        if memory.canBeKept { self.next = next } else { finish(next) }
    }

    private func finish(_ next: Next) {
        guard next != .again else { return memory.startAgain() }
        let test = next == .test ? memory.test : nil
        memory.throwAway()
        onClose(test)
    }
}

/// Every box of the real map. The app can be wrong, so each can be changed.
private struct MemoryMapList: View {
    let memory: MemoryMap
    let comparison: MapComparison

    @Environment(\.palette) private var palette

    var body: some View {
        List {
            Section {
                ForEach(comparison.asked, id: \.self) { row($0) }
            } footer: {
                Text("Wrong? Tap a box to change it.", bundle: .module)
            }
            .groupedRows()
        }
        .groupedPage()
        .frame(minWidth: 340, idealWidth: 380, minHeight: 220, idealHeight: min(CGFloat(comparison.asked.count) * 66 + 120, 560))
        .accessibilityIdentifier("memory.boxes")
    }

    private func row(_ id: UUID) -> some View {
        let isKnown = comparison.found.contains(id)
        return Button { memory.toggle(id) } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isKnown ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isKnown ? palette.positive : palette.textTertiary)
                    .accessibilityHidden(true)
                Text(memory.box(id)?.shownName ?? "")
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isKnown ? L("Remembered") : L("Missing"))
    }
}
