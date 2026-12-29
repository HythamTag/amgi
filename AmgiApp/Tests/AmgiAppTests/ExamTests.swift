import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import PencilKit
import Testing
@testable import SubjectsFeature

/// The same numbers in every run.
private struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 33)
    }
}

@MainActor
@Suite("Exams")
struct ExamTests {
    private let root = URL.temporaryDirectory.appending(path: "ExamTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private var subject: Subject { get throws { try SubjectFiles(root: root).create("RL-\(UUID().uuidString.prefix(4))") } }

    private func file(_ name: String, in folder: String = "") -> SubjectFile {
        SubjectFile(url: root.appending(path: "\(folder)/\(name).pdf"), folder: folder)
    }

    // MARK: Reading a sheet

    @Test func aSheetSaysItsQuestions() {
        let outline = ExamReader.read([
            """
            Reinforcement Learning: Practice Sheet
            Working time: 60 minutes Total: 20 points
            Question 1 (6 points)
            (a) Write the Bellman equation. (3 points)
            Question 2 (8 points)
            Show that a baseline does not change the gradient.
            """,
            "Question 3 (6 points)\nName two reasons for a target network.",
        ])
        #expect(outline.exercises.map(\.page) == [0, 0, 1])
        #expect(outline.exercises.map(\.points) == [6, 8, 6])
        #expect(outline.minutes == 60)
        #expect(outline.total == 20 && !outline.isIncomplete)
    }

    /// On the first page of a solution, with another word than the exercises.
    @Test func aTableOfPointsIsNotTheExercises() {
        let outline = ExamReader.read([
            "Solution\nQuestion 1 10 out of 10 points\nQuestion 2 9 out of 9 points\nTotal: 19 out of 19 points",
            "Exercise 1 External Sensors (10 points)\n1. Range finders: 1 p.", "Exercise 2 Tactile Sensing (9 points)",
        ])
        #expect(outline.exercises.map(\.title) == ["Exercise 1: External Sensors", "Exercise 2: Tactile Sensing"])
        #expect(outline.exercises.map(\.page) == [1, 2])
    }

    /// The exam, its answer sheet and its solution rarely use the same words.
    @Test func theSameExerciseIsFoundOnEverySheet() {
        let exam = ["Exercise 1: Internal/External Sensors", "Exercise 2: External Sensors"]
        func outline(_ all: [(String, Int)]) -> ExamOutline { ExamOutline(exercises: all.map { .init(title: $0.0, page: $0.1) }) }
        let other = outline([("Exercise 1: Internal Sensors", 1), ("Exercise 2: External Sensing", 3)])
        #expect(exam.map { other.pages(of: exam)[$0] } == [1, 3])
        #expect(outline([("Exercise 1", 1), ("Exercise 2", 2)]).pages(of: exam)[exam[1]] == 2)
        #expect(outline([("Exercise 2", 4)]).pages(of: exam) == [exam[1]: 4])
        // Without numbers, and as many: in their order.
        #expect(outline([("Bandits", 0), ("Models", 2)]).pages(of: ["Decision Trees", "Kernels"]) == ["Decision Trees": 0, "Kernels": 2])
        #expect(outline([]).pages(of: exam).isEmpty)
    }

    @Test func aSolutionIsFoundByItsName() {
        let exam = file("E01_SS_2017_Exam", in: "Exams"), solution = file("E01_SS_2017_Sample-Solution", in: "Exams")
        let paper = file("E01_SS_2017_Answer-Sheet", in: "Exams"), other = file("E02_WS_2017-18_Sample-Solution", in: "Exams")
        let mock = file("Mock Exam 2 - Questions"), answers = file("Mock Exam 2 - Solutions")
        let lecture = file("05 Policy Gradient", in: "Lectures"), alone = file("Exam SS23 with solutions")
        let sheets = ExamSheets([lecture, exam, paper, other, solution, mock, answers, alone, file("Exam Cheat Sheet")])
        #expect(sheets.sheets.map(\.name) == [exam, other, mock, alone].map(\.name))
        #expect(sheets.solution(for: exam)?.id == solution.id)
        #expect(sheets.paper(for: exam)?.id == paper.id && sheets.paper(for: mock) == nil)
        #expect(sheets.solution(for: mock)?.id == answers.id)
        #expect(sheets.solution(for: alone) == nil && sheets.showsAnswers(alone))
        #expect(sheets.solution(for: lecture) == nil)
    }

    /// The same names in every folder: only the folder says what it is.
    @Test func aSolutionIsFoundByItsFolder() {
        let name = "05 - Policy Gradient", lecture = file(name, in: "Lectures")
        let question = file(name, in: "Questions"), worksheet = file(name, in: "Worksheets"), solution = file(name, in: "Solutions")
        let sheets = ExamSheets([lecture, question, solution, worksheet, file("06 - Actor Critic", in: "Solutions")])
        #expect(sheets.sheets.map(\.folder) == ["Questions", "Worksheets"])
        #expect(sheets.solution(for: question)?.id == solution.id)
        #expect(sheets.solution(for: worksheet)?.id == solution.id)
        #expect(sheets.showsAnswers(solution))
        #expect([lecture, question, worksheet, solution].map(sheets.isPractice) == [false, true, true, true])
        let mixed = ExamSheets([file("SS 2017", in: "Exams with Solutions"), file("Sheet 3", in: "Exercises/Solutions"), file("Sheet 3", in: "Exercises")])
        #expect(mixed.sheets.map(\.folder) == ["Exams with Solutions", "Exercises"])
        #expect(mixed.solution(for: file("Sheet 3", in: "Exercises"))?.folder == "Exercises/Solutions")
    }

    /// A sheet has the name of its lecture in every folder, so the list says
    /// the folder.
    @Test func theSheetsAreListedAsTheyLieInTheFolder() {
        var loaded = PracticeModel.Loaded()
        loaded.sheets = [file("01 - Bandits", in: "Worksheets"), file("02 - Models", in: "Questions"), file("01 - Bandits", in: "Questions"), file("Exam")]
        #expect(loaded.groups("").map(\.folder) == ["", "Questions", "Worksheets"])
        #expect(loaded.groups("").map(\.sheets.count) == [1, 2, 1])
        let found = loaded.groups("bandits")
        #expect(found.map(\.folder) == ["Questions", "Worksheets"] && found.allSatisfy { $0.sheets.count == 1 })
        #expect(loaded.groups("nothing").isEmpty)
    }

    // MARK: Time

    @Test func theClockStandsStillInABreak() {
        var clock = ExamClock(limit: 3600, used: 600)
        #expect(clock.end == nil && clock.left(at: start) == 3000)
        clock.start(at: start)
        #expect(clock.end == start.addingTimeInterval(3000))
        clock.pause(at: start.addingTimeInterval(100))
        #expect(clock.used(at: start.addingTimeInterval(900)) == 700)
        clock.start(at: start.addingTimeInterval(1000))
        #expect(clock.left(at: start.addingTimeInterval(4000)) == -100)
        #expect([5530, 2480, 59.9, -100, -0.4].map(ExamClock.text) == ["1:32:10", "41:20", "0:59", "+1:40", "0:00"])
    }

    // MARK: Questions

    @Test func everyTopicIsAsked() {
        let pools = [
            ExamMaker.Pool(topic: "A", seen: Array(1...20), weak: [1, 2, 3], new: [21]),
            ExamMaker.Pool(topic: "B", seen: Array(100...104)), ExamMaker.Pool(topic: "C", seen: [], new: [200]),
        ]
        for seed in 1...20 {
            var dice = Dice(state: UInt64(seed))
            let chosen = ExamMaker.choose(12, from: pools, prefersWeak: true, using: &dice)
            #expect(Set(chosen.map(\.note)).count == 12)
            #expect(chosen.map(\.topic) == chosen.map(\.topic).sorted())
            #expect(Set(chosen.map(\.note)).isSuperset(of: [1, 2, 3]))
            // New cards only when there are not enough others.
            #expect(!chosen.contains { $0.topic == "C" })
        }
        let points = ExamMaker.points([2, 8, 5, 3], total: 60)
        #expect(points.reduce(0, +) == 60)
        #expect(points[1] > points[2] && points[2] > points[3] && points[3] > points[0])
        #expect(ExamMaker.points([2, 2, 2], total: 1) == [1, 1, 1])
    }

    @Test func partsOfADeckAreTopics() {
        func deck(_ id: Int64, _ name: String, _ children: [DeckTreeNode] = []) -> DeckTreeNode {
            DeckTreeNode(id: DeckID(id), name: name, fullName: name, children: children)
        }
        #expect(ExamCards.topics(of: deck(1, "RL")).map(\.query) == ["deck:\"RL\""])
        let whole = ExamCards.topics(of: deck(1, "RL", [deck(2, "RL::01 Bandits"), deck(3, "RL::02 MDPs")]))
        #expect(whole.map(\.name) == ["01 Bandits", "02 MDPs", "RL"])
        #expect(whole.last?.query == "deck:\"RL\" -deck:\"RL::*\"")
        let inside = ExamCards.topics(of: deck(1, "KIT", [deck(2, "KIT::RL", [deck(3, "KIT::RL::01"), deck(4, "KIT::RL::02")])]))
        #expect(inside.map(\.name) == ["01", "02", "RL", "KIT"])
        // The same name twice closed the app when an exam was made.
        let twice = ExamCards.topics(of: deck(1, "RL", [deck(2, "RL::RL", [deck(3, "RL::RL::RL")])]))
        #expect(Set(twice.map(\.name)).count == 3)
        #expect(twice.first?.name == "RL")
    }

    @Test func anExamComesFromTheCards() async throws {
        let exam = try await withDependencies {
            $0.noteClient.searchIDs = { query, _ in
                if query.contains("rated:30:1") { return [NoteID(1)] }
                return query.contains("-is:new") ? (1...5).map { NoteID($0) } : [NoteID(9)]
            }
            $0.noteClient.fetch = { NoteRecord(id: $0, guid: "g", mid: NotetypeID(1), mod: 0, flds: "Question \($0.rawValue)\u{1f}Answer", sfld: "", csum: 0) }
        } operation: {
            let pools = try await ExamCards().pools([.init(name: "Bandits", query: "deck:\"RL\"")])
            #expect(pools == [ExamMaker.Pool(topic: "Bandits", seen: [1, 2, 3, 4, 5], weak: [1], new: [9])])
            return try await ExamCards().exam(.init(minutes: 30, count: 4), from: pools)
        }
        #expect(exam.questions.count == 4 && exam.points == 30 && exam.minutes == 30)
        #expect(exam.questions.allSatisfy { $0.topic == "Bandits" && $0.title == "Question \($0.note ?? 0)" })
        #expect(exam.questions.contains { $0.note == 1 })
    }

    // MARK: Tries

    @Test func aTryIsKeptBesideItsSheet() throws {
        let files = SubjectFiles(root: root), subject = try subject
        defer { try? FileManager.default.removeItem(at: root) }
        let sheet = SubjectFile(url: subject.url.appending(path: "Exams/WS24.pdf"), folder: "Exams")
        let exam = ExamTry(started: start, minutes: 90, questions: [.init(title: "1", points: 4), .init(title: "2", points: 6)])
        let kept = KeptTry(place: files.newPlace(for: exam, on: sheet, in: subject), exam: exam, sheet: sheet)
        let run = ExamRun(kept, in: subject)
        run.goOn(now: start)
        run.pause(now: start.addingTimeInterval(120))
        #expect(files.tries(of: sheet, in: subject).first?.exam.seconds == 120)
        run.goOn(now: start.addingTimeInterval(500))
        run.handIn(now: start.addingTimeInterval(560))
        #expect(run.exam.seconds == 180 && run.isHandedIn && run.exam.percent == nil)
        run.give(9, to: run.exam.questions[0].id)
        run.give(3, to: run.exam.questions[1].id)
        let again = try #require(files.tries(of: sheet, in: subject).first)
        #expect(again.exam == run.exam)
        #expect(again.exam.got == 7 && again.exam.percent == 70 && again.exam.missed.map(\.title) == ["2"])
        // What is worth less can't give more.
        run.setPoints(2, of: run.exam.questions[0].id)
        #expect(run.exam.got == 5)
        try files.delete(again)
        #expect(files.tries(of: sheet, in: subject).isEmpty)
    }

    @Test func everyQuestionHasItsPaper() throws {
        let files = SubjectFiles(root: root), subject = try subject
        defer { try? FileManager.default.removeItem(at: root) }
        let exam = ExamTry(minutes: nil, questions: [.init(title: "1", points: 4, note: 1), .init(title: "2", points: 6, note: 2)])
        let kept = KeptTry(place: files.newPlace(for: exam, on: nil, in: subject), exam: exam)
        let run = ExamRun(kept, in: subject), first = run.exam.questions[0].id
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: 200, y: 40)].enumerated().map { index, place in
            PKStrokePoint(location: place, timeOffset: Double(index), size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        run.write(PKDrawing(strokes: [PKStroke(ink: PKInk(.pen), path: PKStrokePath(controlPoints: points, creationDate: start))]), for: first)
        #expect(run.answered == [first])
        run.save()
        let later = ExamRun(try #require(files.cardExams(in: subject).first), in: subject)
        #expect(later.answered == [first])
        #expect(files.contents(of: subject) == SubjectContents())
        later.write(PKDrawing(), for: first)
        later.save()
        #expect(ExamRun(kept, in: subject).answered.isEmpty)
    }

    @Test func onlyTheLastAnswerCounts() {
        func exam(_ day: Double, _ got: [Int64: Double]) -> ExamTry {
            ExamTry(started: start.addingTimeInterval(day * 86_400), minutes: 60, handedIn: start, questions: got.sorted { $0.key < $1.key }.map {
                .init(title: "\($0.key)", points: 10, got: $0.value, note: $0.key, topic: $0.key < 10 ? "Bandits" : "MDPs")
            })
        }
        let tries = [exam(0, [1: 2, 2: 3, 11: 10]), exam(1, [1: 9, 12: 5])]
        #expect(ExamTry.missedNotes(tries) == [12, 2])
        #expect(ExamTry.topics(tries).map(\.name) == ["Bandits", "MDPs"])
        #expect(ExamTry.topics(tries).map(\.got) == [12, 15])
        // The exercises of old exams have their topic in their name.
        let old = [
            ("Exercise 2: Tactile and Visual Sensing", 4.0), ("Task 2: Visual and Tactile Sensing", 2), ("Exercise 3: Tactile and Visual Sensing", 3),
            ("Exercise 4: SLAM", 8), ("Exercise 5", 1), ("Question 1: Why is the variance smaller?", 1),
        ].map { ExamTry.Question(title: $0.0, points: 9, got: $0.1) }
        #expect(ExamTry.topics([ExamTry(minutes: nil, questions: old)]) == [
            ExamTry.Topic(name: "Tactile and Visual Sensing", got: 9, points: 27), ExamTry.Topic(name: "SLAM", got: 8, points: 9),
        ])
    }

    @Test func exercisesOfManySheetsMeetByTopic() throws {
        func sheet(_ name: String, _ titles: String...) -> (file: SubjectFile, outline: ExamOutline) {
            let exercises = titles.enumerated().map { ExamOutline.Exercise(title: $0.element, page: $0.offset, points: 9) }
            return (SubjectFile(url: root.appending(path: name + ".pdf"), folder: "Exams"), ExamOutline(exercises: exercises))
        }
        let topics = ExerciseTopic.all(in: [
            sheet("2023", "Exercise 1: SLAM", "Exercise 2: Active Vision", "Exercise 3: Sensors"),
            sheet("2024", "Task 1: Active Vision", "Task 2: Localisation and SLAM"),
            sheet("2025", "Task 1: SLAM", "Task 2: Active Vision and Gaze Stabilization", "Task 3"),
            sheet("2026", "Exercise 1: Localisation and SLAM"),
        ])
        #expect(topics.map(\.name) == ["SLAM", "Active Vision"])
        #expect(topics.first?.exercises.map(\.title) == ["Exercise 1: SLAM", "Task 2: Localisation and SLAM", "Task 1: SLAM", "Exercise 1: Localisation and SLAM"])
        #expect(topics.first?.isPart(of: "Localisation and SLAM") == true)
        #expect(topics.last?.isPart(of: "Localisation and SLAM") == false)
        // Its lecture's cards are the ones nearest to the top.
        let inner = DeckTreeNode(id: DeckID(3), name: "SLAM", fullName: "R3::09 SLAM::SLAM")
        let slam = DeckTreeNode(id: DeckID(2), name: "09 SLAM", fullName: "R3::09 SLAM", children: [inner])
        let deck = DeckTreeNode(id: DeckID(1), name: "R3", fullName: "R3", children: [slam])
        let actions = TopicActions(deck: deck, solve: { _ in }, read: { _ in }, study: { _ in })
        #expect(actions.cards(about: topics[0])?.id == slam.id)
        #expect(actions.cards(about: topics[1]) == nil)
    }

    /// The same lecture has other spellings in the deck and on its sheets.
    @Test func aLectureFindsItsCardsAndSheets() {
        func deck(_ id: Int64, _ name: String, _ children: [DeckTreeNode] = []) -> DeckTreeNode {
            DeckTreeNode(id: DeckID(id), name: name, fullName: name, children: children)
        }
        let folder = deck(1, "Robotics", [
            deck(2, "Lecture 01 - Introduction", [deck(3, "04 - Problems")]), deck(4, "Lecture 04 - Value-Based Methods", [deck(5, "06 - Critic")]),
            deck(6, "Lecture 06 - Off-Policy Actor-Critic"), deck(7, "09"),
        ])
        let found = ["Lecture 01 - Introduction", "04 - Value Based Methods", "06 - Offpolicy Actor Critic", "09 - SLAM", "03a - Questions", "Handout"]
            .map { LectureKin($0).deck(in: folder)?.id.rawValue }
        #expect(found == [2, 4, 6, 7, nil, nil])
        // A deck without the lectures says nothing.
        #expect(LectureKin("04 - Value Based Methods").deck(in: deck(8, "All", [deck(9, "04 - Problems")])) == nil)

        let lecture = LectureKin("05 - Tactile Sensors")
        #expect(lecture.fits("Lecture 05 - Tactile Sensors - Questions"))
        #expect(lecture.fits("Worksheet 5: Tactile Sensor"))
        #expect(LectureKin("Lecture 01 - Introduction").fits("01 - Introduction - Questions"))
        #expect(lecture.fits("Tactile Sensors"))
        #expect(!lecture.fits("Mock Exam 05") && !lecture.fits("Lecture 06 - Tactile Sensors"))
        #expect(LectureKin("Policy Gradients").fits("Policy gradient"))
        #expect(!LectureKin("Policy Gradients").fits("Exam Winter"))
    }

    /// Everything about one lecture, wherever it lies in the folder.
    @Test @MainActor func oneLectureWithAllThatBelongsToIt() async throws {
        let files = SubjectFiles(root: root), subject = try subject
        for path in ["Lectures/05 - Tactile Sensors", "Lectures/06 - Robot Vision", "Worksheets/05 - Tactile Sensors", "Worksheets/06 - Robot Vision"] {
            let url = subject.url.appending(path: path + ".pdf")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("%PDF".utf8).write(to: url)
        }
        let file = try #require(files.contents(of: subject).documents.first { $0.folder == "Lectures" && $0.name.hasPrefix("05") })
        #expect(file.isLecture)
        let writing = files.writing(on: file, of: subject)
        var index = writing.loadIndex()
        index.lastPage = 11
        index.covers = [Cover(id: UUID(), page: 2, rect: CGRect(x: 0, y: 0, width: 50, height: 50))]
        try writing.save(index)
        var settings = files.settings(of: subject)
        settings.deckID = 1
        try files.save(settings, of: subject)
        let tree = [DeckTreeNode(id: DeckID(1), name: "R3", fullName: "R3", children: [
            DeckTreeNode(id: DeckID(5), name: "Lecture 05 - Tactile Sensors", fullName: "R3::Lecture 05 - Tactile Sensors"),
        ])]
        let model = withDependencies { $0.deckClient.fetchTree = { tree } } operation: {
            withDependencies { $0.collectionStore = CollectionStore(profileID: { "test" }) } operation: {
                LectureStudyModel(file: file, subject: subject, files: files)
            }
        }
        await model.load(isOpen: false)
        #expect(!model.isEmpty)
        #expect(model.page == 11)
        #expect(model.deck?.id == DeckID(5))
        #expect(model.sheets.map(\.id) == ["Worksheets/05 - Tactile Sensors.pdf"])
        #expect(model.tests.map(\.file.id) == [file.id])
        #expect(model.topics.isEmpty && model.videos.isEmpty)
    }

    /// One exercise alone: begun once, and the whole sheet has no result of it.
    @Test func oneExerciseAlone() throws {
        let files = SubjectFiles(root: root), subject = try subject
        let folder = subject.url.appending(path: "Exams")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["Exam 2024", "Exam 2024 Solution"] { try Data("%PDF".utf8).write(to: folder.appending(path: name + ".pdf")) }
        let documents = files.contents(of: subject).documents
        let sheet = try #require(documents.first { $0.name == "Exam 2024" }), solution = try #require(documents.first { $0.name != "Exam 2024" })
        let exercise = Exercise(file: sheet, title: "Exercise 4: SLAM", page: 3, points: 8)
        let begun = try files.begin(exercise, in: subject)
        #expect(begun.exam.questions.map(\.page) == [3])
        #expect(begun.exam.minutes == nil)
        #expect(begun.exam.solution == solution.id)
        #expect(try files.begin(exercise, in: subject).id == begun.id)
        var done = begun.exam
        done.handedIn = start
        done.questions[0].got = 4
        try begun.place.save(done)
        #expect(try files.begin(exercise, in: subject).id != begun.id)
        let loaded = PracticeModel.Loaded(sheets: [sheet], bySheet: [sheet.id: files.tries(of: sheet, in: subject)])
        #expect(loaded.tries(of: sheet).isEmpty)
        #expect(loaded.result(of: exercise)?.got == 4)
    }
}
