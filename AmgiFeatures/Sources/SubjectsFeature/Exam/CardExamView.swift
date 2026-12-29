//
//  CardExamView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// An exam with questions from cards: first with the clock, one paper for
/// each question, then beside the solutions.
struct CardExamView: View {
    let run: ExamRun
    let onStudy: (([Int64]) -> Void)?
    let onClose: () -> Void

    @State private var tools = WritingTools()
    /// The cards stay while the exam is open.
    @State private var cards: [UUID: RenderedCard] = [:]
    @State private var missing: Set<UUID> = []

    var body: some View {
        NavigationStack {
            Group {
                if run.isHandedIn {
                    CardExamCheck(run: run, card: run.question.flatMap { cards[$0.id] }, isMissing: isMissing, onStudy: onStudy, onClose: close)
                } else {
                    CardExamWriting(run: run, tools: tools, card: run.question.flatMap { cards[$0.id] }, isMissing: isMissing, onClose: close)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: run.question?.id) { await loadCard() }
        .subjectError(Binding(get: { run.error }, set: { run.error = $0 }))
    }

    private var isMissing: Bool { run.question.map { missing.contains($0.id) } ?? false }

    private func loadCard() async {
        guard let question = run.question, cards[question.id] == nil else { return }
        let card = if let note = question.note { await ExamCards().card(of: note) } else { RenderedCard?.none }
        guard !Task.isCancelled else { return }
        if let card { cards[question.id] = card } else { missing.insert(question.id) }
    }

    private func close() {
        run.save()
        onClose()
    }
}

/// One side of the card, or its title when the card is gone.
private struct QuestionFace: View {
    let question: ExamTry.Question
    let card: RenderedCard?
    let isMissing: Bool

    @Environment(\.cardPreview) private var cardPreview
    @Environment(\.palette) private var palette

    var body: some View {
        if let card {
            cardPreview?.card(html: card.frontHTML, css: card.cardCSS, isAnswerSide: false, ordinal: 0)
        } else if isMissing {
            Text(question.title)
                .amgiFont(.cardTitle)
                .foregroundStyle(palette.textPrimary)
                .padding(AmgiSpacing.lg)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Writing

private struct CardExamWriting: View {
    let run: ExamRun
    let tools: WritingTools
    let card: RenderedCard?
    let isMissing: Bool
    let onClose: () -> Void

    @State private var isPaused = false
    @State private var asksToHandIn = false
    @State private var isQuestionLarge = false
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let layout = sizeClass == .compact ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            QuestionRail(run: run, isAcross: sizeClass == .compact)
            if let question = run.question { page(question) }
        }
        .background(palette.background)
        .overlay(alignment: .bottom) { PenBar(tools: tools).padding(.bottom, AmgiSpacing.sm) }
        .overlay { if isPaused { ExamBreak { isPaused = false } } }
        .toolbar { toolbar }
        .examClock(run, tools: tools, isPaused: $isPaused) { run.handIn() }
        .sheet(isPresented: $asksToHandIn) { HandInSheet(run: run) }
    }

    private func page(_ question: ExamTry.Question) -> some View {
        GeometryReader { space in
            VStack(spacing: AmgiSpacing.sm) {
                VStack(spacing: 0) {
                    header(question)
                    QuestionFace(question: question, card: card, isMissing: isMissing)
                }
                .frame(height: space.size.height * (isQuestionLarge ? 0.62 : 0.32))
                .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
                .clipShape(.rect(cornerRadius: AmgiRadius.inset))
                PaperCanvas(drawing: run.drawing(for: question.id), tools: tools, width: PaperLayout.pageWidth) { run.write($0, for: question.id) }
                    .id(question.id)
                    .clipShape(.rect(cornerRadius: AmgiRadius.inset))
                    .overlay(alignment: .bottomTrailing) { actions(question) }
            }
        }
        .padding(AmgiSpacing.sm)
        .ignoresSafeArea(edges: .bottom)
    }

    private func header(_ question: ExamTry.Question) -> some View {
        HStack {
            Text("Question \(run.open + 1)", bundle: .module)
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text(question.points.pointsText)
                .foregroundStyle(palette.textPrimary)
            Button(isQuestionLarge ? L("Show Less") : L("Show More"), systemImage: isQuestionLarge ? "chevron.up" : "chevron.down") {
                withAnimation(AmgiMotion.quick) { isQuestionLarge.toggle() }
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
        }
        .amgiFont(.captionBold)
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.sm)
    }

    private func actions(_ question: ExamTry.Question) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button(question.isMarked ? L("Marked") : L("Mark for Later"), systemImage: question.isMarked ? "flag.fill" : "flag") {
                run.toggleMark(question.id)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("exam.mark")
            if run.open + 1 < run.exam.questions.count {
                Button(L("Next")) { run.go(to: run.open + 1) }
                    .buttonStyle(.amgiProminent)
                    .accessibilityIdentifier("exam.next")
            } else {
                Button(L("Hand In")) { asksToHandIn = true }
                    .buttonStyle(.amgiProminent)
            }
        }
        .buttonBorderShape(.capsule)
        .padding(AmgiSpacing.sm)
        .amgiMaterial(.regular, in: .capsule)
        .padding(AmgiSpacing.md)
        // Above the pens.
        .padding(.bottom, WritingTools.barHeight)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Close"), systemImage: "xmark", action: onClose).labelStyle(.iconOnly)
                .accessibilityHint(L("The clock stands still until you come back"))
        }
        ToolbarItem(placement: .principal) { ExamClockLabel(run: run) { isPaused = true } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(L("Hand In")) { asksToHandIn = true }
                .accessibilityIdentifier("exam.handIn")
        }
    }
}

/// The numbers of all questions: green has something on its paper, a dot is
/// one to look at again.
private struct QuestionRail: View {
    let run: ExamRun
    let isAcross: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView(isAcross ? .horizontal : .vertical) {
            let layout = isAcross ? AnyLayout(HStackLayout(spacing: AmgiSpacing.xs)) : AnyLayout(VStackLayout(spacing: AmgiSpacing.xs))
            layout {
                ForEach(Array(run.exam.questions.enumerated()), id: \.element.id) { index, question in number(index, question) }
            }
            .padding(AmgiSpacing.sm)
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: !isAcross, vertical: isAcross)
    }

    private func number(_ index: Int, _ question: ExamTry.Question) -> some View {
        let isOpen = index == run.open, isAnswered = run.answered.contains(question.id)
        return Button { run.go(to: index) } label: {
            Text(index + 1, format: .number)
                .amgiFont(.bodyEmphasis, .monospacedDigits)
                .foregroundStyle(isOpen ? palette.onAccent : isAnswered ? palette.positive : palette.textPrimary)
                .frame(width: 44, height: 44)
                .background(isOpen ? palette.accentFill : isAnswered ? palette.positive.opacity(0.15) : palette.surfaceElevated, in: .circle)
                .overlay(alignment: .topTrailing) {
                    if question.isMarked { Circle().fill(palette.warning).frame(width: 10, height: 10) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Question \(index + 1)"))
        .accessibilityValue([isAnswered ? L("Answered") : L("Empty"), question.isMarked ? L("Marked") : nil].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

private struct HandInSheet: View {
    let run: ExamRun

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var marked: [Int] { run.exam.questions.indices.filter { run.exam.questions[$0].isMarked } }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("Hand in now?", bundle: .module)
                    .amgiFont(.sectionHeading)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if run.exam.minutes != nil { Text(ExamText.left(run)).foregroundStyle(palette.textSecondary) }
            }
            let answered = run.answered.count, empty = run.exam.questions.count - answered
            HStack(spacing: AmgiSpacing.lg) {
                Text("\(answered) answered", bundle: .module).foregroundStyle(palette.positive)
                if empty > 0 { Text("\(empty) empty", bundle: .module).foregroundStyle(palette.warning) }
            }
            .amgiFont(.bodyEmphasis)
            if let first = marked.first {
                Button(L("Look at the Marked Ones First: \(marked.map { ($0 + 1).formatted() }.formatted(.list(type: .and)))"), systemImage: "flag") {
                    run.go(to: first)
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            HStack(spacing: AmgiSpacing.md) {
                Button(L("Go Back")) { dismiss() }
                    .buttonStyle(.bordered)
                Button(L("Hand In")) { end(isStopped: false) }
                    .buttonStyle(.amgiProminent)
                    .accessibilityIdentifier("exam.handIn.yes")
            }
            .controlSize(.large)
            Button(L("Stop Without Handing In")) { end(isStopped: true) }
        }
        .amgiFont(.body)
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.medium])
    }

    private func end(isStopped: Bool) {
        dismiss()
        run.handIn(isStopped: isStopped)
    }
}

// MARK: - Checking

private struct CardExamCheck: View {
    let run: ExamRun
    let card: RenderedCard?
    let isMissing: Bool
    let onStudy: (([Int64]) -> Void)?
    let onClose: () -> Void

    @State private var showsPoints = false
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        GeometryReader { space in
            if sizeClass == .compact || space.size.width < 900 {
                ScrollView {
                    VStack(spacing: AmgiSpacing.lg) {
                        ExamScore(exam: run.exam, onStudy: onStudy)
                        if let question = run.question { answer(question, isWide: false).frame(minHeight: 700) }
                    }
                    .padding(AmgiSpacing.lg)
                }
            } else {
                HStack(alignment: .top, spacing: AmgiSpacing.lg) {
                    ScrollView { ExamScore(exam: run.exam, onStudy: onStudy) }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: 320)
                    if let question = run.question { answer(question, isWide: true) }
                }
                .padding(AmgiSpacing.lg)
            }
        }
        .background(palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) { ExamPointsBar(run: run, showsSum: false) { showsPoints = true } }
        .navigationTitle(L("Check Your Answers"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done"), action: onClose).accessibilityIdentifier("exam.done")
            }
        }
        .sheet(isPresented: $showsPoints) { ExamPointsSheet(run: run) }
    }

    private func answer(_ question: ExamTry.Question, isWide: Bool) -> some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: AmgiSpacing.md)) : AnyLayout(VStackLayout(spacing: AmgiSpacing.md))
        return layout {
            part(L("Your Answer")) { OwnAnswer(drawing: run.drawing(for: question.id)) }
            part(L("Solution")) {
                if isMissing {
                    ContentUnavailableView(L("This card was deleted"), systemImage: "rectangle.slash")
                } else {
                    CardFace(card: card)
                }
            }
        }
        .id(question.id)
    }

    private func part(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .padding(AmgiSpacing.md)
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
        .clipShape(.rect(cornerRadius: AmgiRadius.inset))
    }
}

/// What was written, only to look at.
private struct OwnAnswer: View {
    let drawing: PKDrawing

    var body: some View {
        if drawing.strokes.isEmpty {
            ContentUnavailableView(L("Nothing written"), systemImage: "pencil.slash")
        } else {
            ScrollView {
                let area = CGRect(x: 0, y: 0, width: PaperLayout.pageWidth, height: drawing.bounds.maxY + 40)
                Image(uiImage: picture(area))
                    .resizable()
                    .aspectRatio(area.width / area.height, contentMode: .fit)
                    .accessibilityLabel(L("Your Answer"))
            }
            .background(Color(uiColor: PaperTint.white.color))
        }
    }

    /// Paper is white in every theme, so the ink must not turn light.
    private func picture(_ area: CGRect) -> UIImage {
        var picture = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            picture = drawing.image(from: area, scale: min(1.5, 6000 / area.height))
        }
        return picture
    }
}

/// How many points, and where they were lost.
private struct ExamScore: View {
    let exam: ExamTry
    let onStudy: (([Int64]) -> Void)?

    @Environment(\.palette) private var palette

    private var missed: [Int64] { exam.missed.compactMap(\.note) }

    var body: some View {
        VStack(spacing: AmgiSpacing.lg) {
            VStack(spacing: AmgiSpacing.xs) {
                Text("\(exam.got.points) of \(exam.points.points)", bundle: .module)
                    .amgiFont(.displayHero)
                    .foregroundStyle(palette.textPrimary)
                Text(exam.isChecked ? L("points in \(L("\(max(Int(exam.seconds / 60), 1)) minutes"))") : L("Give yourself points for every question"))
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: .infinity)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
            let topics = ExamTry.topics([exam])
            if topics.count > 1 {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    Text("By topic", bundle: .module).amgiFont(.cardTitle).foregroundStyle(palette.textPrimary)
                    ForEach(topics) { TopicBar(topic: $0) }
                }
                .padding(AmgiSpacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
            }
            if let onStudy, exam.isChecked, !missed.isEmpty {
                Button(L("Study the \(L("\(missed.count) missed questions"))")) { onStudy(missed) }
                    .buttonStyle(AmgiPrimaryButtonStyle())
                    .accessibilityIdentifier("exam.study")
            }
        }
        .amgiFont(.body)
    }
}

struct TopicBar: View {
    let topic: ExamTry.Topic
    /// There is more behind it.
    var isLink = false

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack {
                Text(topic.name).foregroundStyle(palette.textPrimary).lineLimit(2)
                Spacer(minLength: AmgiSpacing.md)
                Text("\(topic.got.points) of \(topic.points.points)", bundle: .module)
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
                if isLink {
                    Image(systemName: "chevron.forward")
                        .imageScale(.small)
                        .foregroundStyle(palette.textTertiary)
                        .accessibilityHidden(true)
                }
            }
            ProgressView(value: min(max(topic.share, 0), 1))
                .tint(topic.share < 0.5 ? palette.warning : palette.positive)
                .accessibilityHidden(true)
        }
        .amgiFont(.body)
    }
}
