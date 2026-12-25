import CoreGraphics
import Foundation
import Testing
import Theme
@testable import SubjectsFeature

/// The tree of a mind map and where its boxes lie, without a screen.
@Suite("Maps: tree and places")
struct MapLogicTests {
    /// Always the same numbers.
    private struct Dice {
        var state: UInt64
        mutating func roll(_ sides: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(max(sides, 1)))
        }
    }

    private func small() -> (map: MindMap, a: UUID, b: UUID, a1: UUID, a2: UUID) {
        var map = MindMap(title: "Policy Gradient", center: CGPoint(x: 6000, y: 6000))
        let a = map.add(MapBox(title: "Gradient"), under: map.middle.id)
        let b = map.add(MapBox(title: "Baselines"), under: map.middle.id)
        let a1 = map.add(MapBox(title: "Log trick"), under: a)
        let a2 = map.add(MapBox(title: "REINFORCE"), under: a)
        return (map, a, b, a1, a2)
    }

    private func sizes(_ map: MindMap, _ dice: inout Dice) -> [UUID: MapSize] {
        var sizes: [UUID: MapSize] = [:]
        for box in map.boxes {
            let head = CGFloat(44 + dice.roll(3) * 24)
            sizes[box.id] = MapSize(size: CGSize(width: CGFloat(160 + dice.roll(300)), height: head + CGFloat(dice.roll(3) * dice.roll(120))), head: head)
        }
        return sizes
    }

    private func same(_ map: MindMap) -> [UUID: MapSize] {
        Dictionary(uniqueKeysWithValues: map.boxes.map { ($0.id, MapSize(size: CGSize(width: 200, height: 100), head: 44)) })
    }

    private func titles(_ map: MindMap, below id: UUID) -> [String] { map.children(of: id).map(\.title) }

    // MARK: Tree

    @Test func newBranchesGetTheirOwnColour() {
        let (map, a, b, a1, _) = small()
        #expect(map.tint(of: a) != map.tint(of: b))
        #expect(map.tint(of: a1) == map.tint(of: a))
        #expect(map[a1]?.colourName == nil)
        #expect(map.rows().map(\.level) == [0, 1, 2, 2, 1])
        #expect(map.levels == 2)
    }

    @Test func aBoxComesBesideAnotherOne() {
        var (map, a, _, a1, a2) = small()
        map.add(MapBox(title: "between"), beside: a1)
        map.add(MapBox(title: "first"), beside: a1, isBefore: true)
        map.add(MapBox(title: "last"), beside: a2)
        #expect(titles(map, below: a) == ["first", "Log trick", "between", "REINFORCE", "last"])
        // Nothing can be beside the middle.
        map.add(MapBox(title: "branch"), beside: map.middle.id)
        #expect(titles(map, below: map.middle.id) == ["Gradient", "Baselines", "branch"])
    }

    @Test func aBranchMovesWithEverythingBelowIt() {
        var (map, a, b, a1, a2) = small()
        let green = map.tint(of: b)
        map.move([a], under: b)
        #expect(map[a]?.parent == b && map[a1]?.parent == a)
        #expect(map.tint(of: a1) == green)
        // Never below itself.
        map.move([b], under: a1)
        #expect(map[b]?.parent == map.middle.id)
        // Out of a branch it keeps the colour it had there.
        map.move([a2], under: map.middle.id, before: b)
        #expect(titles(map, below: map.middle.id) == ["REINFORCE", "Baselines"])
        #expect(map.tint(of: a2) == green)
        map.move([map.middle.id], under: b)
        #expect(map.middle.parent == nil)
    }

    @Test func movingTwoOfOneBranchMovesItOnce() {
        var (map, a, b, a1, _) = small()
        map.move([a, a1], under: b)
        #expect(map[a]?.parent == b && map[a1]?.parent == a)
        #expect(map.boxes.count == 5)
    }

    @Test func twoBoxesBecomeOne() {
        var (map, a, b, a1, a2) = small()
        map.change(a) { $0.parts = [MapPart(.words(TypedText(plain: "words of a")))]; $0.cards = [1, 2] }
        map.change(b) { $0.parts = [MapPart(.words(TypedText(plain: "words of b")))]; $0.cards = [2, 3] }
        map.connect(a, b)
        map.connect(a1, a)
        map.join(a, into: b)
        #expect(map[a] == nil)
        #expect(map[b]?.title == "Baselines")
        #expect(map[b]?.parts.map(\.words) == ["words of b", "Gradient", "words of a"])
        #expect(map[b]?.cards == [2, 3, 1])
        #expect(titles(map, below: b) == ["Log trick", "REINFORCE"])
        // The line between the two is gone, the other one goes to the new box.
        #expect(map.lines.map { [$0.from, $0.to] } == [[a1, b]])
        // Also into a box that is below it.
        map.join(b, into: a2)
        #expect(map[a2]?.parent == map.middle.id && map[a1]?.parent == map.middle.id)
        #expect(map.boxes.count == 3)
    }

    @Test func takingOffABoxTakesWhatIsBelowIt() {
        var (map, a, b, a1, _) = small()
        map.connect(a1, b)
        map.remove([a, map.middle.id])
        #expect(map.boxes.map(\.title) == ["Policy Gradient", "Baselines"])
        #expect(map.lines.isEmpty)
    }

    @Test func linesAreThereOnce() {
        var (map, a, b, _, _) = small()
        let first = map.connect(a, b)
        #expect(map.connect(b, a) == first)
        #expect(map.connect(a, a) == nil)
        #expect(map.lines.count == 1)
    }

    @Test func foldingToALevel() {
        var (map, a, b, a1, _) = small()
        let deep = map.add(MapBox(title: "deep"), under: a1)
        map.fold(to: 1)
        #expect(map.rows().map(\.box.title) == ["Policy Gradient", "Gradient", "Baselines"])
        #expect(map[b]?.isFolded == false, "Nothing is below it")
        #expect(map.hidden(below: a) == 3)
        map.reveal(deep)
        #expect(map.rows().count == 6)
        map.fold(to: 2)
        #expect(map.rows().count == 5)
        map.fold(to: 9)
        #expect(map.rows().count == 6)
        // A new box is in sight at once.
        map.setFolded(true, [a])
        map.add(MapBox(title: "new"), under: a)
        #expect(map[a]?.isFolded == false)
        // The middle never folds: nothing would be left.
        map.setFolded(true, [map.middle.id])
        #expect(!map.middle.isFolded)
    }

    @Test func findingLooksIntoTheBoxes() {
        var (map, a, _, a1, _) = small()
        map.change(a1) { $0.parts = [MapPart(.formula(tex: "\\nabla \\log p", file: "x.pdf"))] }
        map.setFolded(true, [a])
        #expect(map.find("log").map(\.id) == [a1])
        #expect(map.find("GRADIENT").count == 2)
        #expect(map.find(" ").isEmpty)
    }

    // MARK: Files

    @Test func aMapComesBackAsItWasSaved() throws {
        var (map, a, b, _, _) = small()
        map.connect(a, b)
        map.change(a) { $0.parts = [MapPart(.words(TypedText(plain: "words"))), MapPart(.writing(file: "w.ink"), size: CGSize(width: 9, height: 9))] }
        map.shape = .down
        let again = try JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(map))
        #expect(again == map)
    }

    @Test func whatANewerVersionAddsIsLeftOut() throws {
        let id = UUID(), child = UUID(), lost = UUID()
        let json = """
            {"center":[10,20],"shape":"spiral","boxes":[
            {"id":"\(id)","title":"Middle","parts":[{"id":"\(UUID())","content":{"hologram":{}},"size":[1,1]}]},
            {"id":"\(child)","title":"Child","parent":"\(id)","shape":"cube"},
            {"id":"\(lost)","title":"Lost","parent":"\(UUID())"},
            {"id":"\(child)","title":"Twice","parent":"\(id)"},
            {"title":"No name"}],
            "lines":[{"id":"\(UUID())","from":"\(id)","to":"\(UUID())","words":"","arrow":"none"}]}
            """
        let map = try JSONDecoder().decode(MindMap.self, from: Data(json.utf8))
        #expect(map.boxes.map(\.title) == ["Middle", "Child", "Lost"])
        #expect(map.boxes[2].parent == id)
        #expect(map.shape == .right && map.isTidy && map.lines.isEmpty)
    }

    @Test func boxesInACircleAreStillThere() {
        let first = UUID(), second = UUID()
        let boxes = [MapBox(title: "Middle"), MapBox(id: first, parent: second, title: "A"), MapBox(id: second, parent: first, title: "B")]
        var map = MindMap(title: "", center: .zero)
        map.setBoxes(boxes)
        #expect(map.rows().count == 3)
    }

    // MARK: Places

    @Test func theMiddleStaysWhereItIs() {
        var (map, a, _, _, _) = small()
        let sizes = same(map)
        for shape in MapShape.allCases {
            map.shape = shape
            let plan = MapPlan(map, sizes: sizes)
            let middle = plan.rects[map.middle.id] ?? .zero
            #expect(abs(middle.midX - 6000) < 0.01 && abs(middle.midY - 6000) < 0.01)
            #expect(plan.folds[map.middle.id] == nil && plan.folds[a] != nil)
        }
    }

    @Test func foldedBoxesHaveNoPlace() {
        var (map, a, _, a1, _) = small()
        map.setFolded(true, [a])
        let plan = MapPlan(map, sizes: same(map))
        #expect(plan.rects.count == 3 && plan.rects[a1] == nil)
        #expect(plan.branches.count == 2 && plan.folds[a] != nil)
    }

    @Test func childrenStandToTheRightInTheirOrder() {
        let (map, a, b, a1, a2) = small()
        let rects = MapPlan(map, sizes: same(map)).rects
        func rect(_ id: UUID) -> CGRect { rects[id] ?? .zero }
        #expect(rect(a).minX == rect(map.middle.id).maxX + MapPlan.across)
        #expect(rect(a1).minX == rect(a).maxX + MapPlan.across)
        #expect(rect(a1).maxY < rect(a2).minY && rect(a2).maxY < rect(b).minY)
    }

    /// Everything below a box, with every shape in every branch: no box on
    /// another one, and no line through a box.
    @Test func nothingLiesOnSomethingElse() {
        var dice = Dice(state: 7)
        for round in 0..<300 {
            var map = MindMap(title: "Middle", center: CGPoint(x: 6000, y: 6000))
            for number in 0..<(2 + dice.roll(28)) {
                let parent = map.boxes[dice.roll(map.boxes.count)].id
                var box = MapBox(title: "\(number)")
                if dice.roll(4) == 0 { box.shape = MapShape.allCases[dice.roll(MapShape.allCases.count)] }
                box.isFramed = dice.roll(8) == 0
                map.add(box, under: parent)
            }
            map.shape = MapShape.allCases[round % MapShape.allCases.count]
            map.setFolded(true, Set(map.boxes.filter { _ in dice.roll(9) == 0 }.map(\.id)))
            let plan = MapPlan(map, sizes: sizes(map, &dice))
            #expect(plan.rects.count == map.rows().count)
            let all = plan.rects.map { (id: $0.key, rect: $0.value) }
            var isFree = true, isClear = true
            for (number, one) in all.enumerated() {
                for other in all[(number + 1)...] where one.rect.intersects(other.rect) { isFree = false }
            }
            for branch in plan.branches where !(map.shape == .star && branch.parent == map.middle.id) {
                for (from, to) in zip(branch.points, branch.points.dropFirst()) {
                    let line = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
                    for box in all where box.rect.insetBy(dx: 1, dy: 1).intersects(line.insetBy(dx: -0.1, dy: -0.1)) { isClear = false }
                }
            }
            #expect(isFree, "Round \(round), \(map.shape)")
            #expect(isClear, "Round \(round), \(map.shape)")
        }
    }

    @Test func aFrameHoldsItsBranchAndNothingElse() {
        var (map, a, b, a1, a2) = small()
        map.change(a) { $0.isFramed = true }
        let plan = MapPlan(map, sizes: same(map)), frame = plan.frames[a] ?? .zero
        for id in [a, a1, a2] { #expect(frame.contains(plan.rects[id] ?? .infinite)) }
        #expect(!frame.intersects(plan.rects[b] ?? .infinite))
    }

    // MARK: By hand

    @Test func boxesStayWhereSomeonePutsThem() {
        var (map, a, b, a1, _) = small()
        let sizes = same(map), tidy = MapPlan(map, sizes: sizes)
        map.keepPlaces(tidy)
        #expect(MapPlan(map, sizes: sizes).rects == tidy.rects)
        map.shift([a], by: CGSize(width: 500, height: -300))
        let moved = MapPlan(map, sizes: sizes)
        #expect(moved.rects[a] == tidy.rects[a]?.offsetBy(dx: 500, dy: -300))
        #expect(moved.rects[a1] == tidy.rects[a1]?.offsetBy(dx: 500, dy: -300))
        #expect(moved.rects[b] == tidy.rects[b])
        // A new one finds a free place.
        let new = map.add(MapBox(title: "new"), under: a)
        var more = sizes
        more[new] = MapSize(size: CGSize(width: 200, height: 100), head: 44)
        let plan = MapPlan(map, sizes: more)
        #expect(plan.rects.count == 6)
        for (id, rect) in plan.rects where id != new { #expect(plan.rects[new]?.intersects(rect) == false) }
        map.tidyUp()
        map.remove([new])
        #expect(MapPlan(map, sizes: sizes).rects == tidy.rects)
    }

    @Test func theMiddleTakesTheWholeMapAlong() {
        var (map, a, _, _, _) = small()
        let sizes = same(map), before = MapPlan(map, sizes: sizes)
        map.shift([map.middle.id], by: CGSize(width: 40, height: 50))
        #expect(MapPlan(map, sizes: sizes).rects[a] == before.rects[a]?.offsetBy(dx: 40, dy: 50))
    }

    // MARK: Dragging

    @Test func whereADraggedBoxGoes() {
        let (map, a, b, a1, a2) = small()
        let plan = MapPlan(map, sizes: same(map))
        func rect(_ id: UUID) -> CGRect { plan.rects[id] ?? .zero }
        func drop(_ x: CGFloat, _ y: CGFloat, _ ids: Set<UUID>) -> MapDrop? { MapDrop.at(CGPoint(x: x, y: y), on: map, plan, dragging: ids) }
        #expect(drop(rect(b).midX, rect(b).midY, [a1]) == .onto(b))
        #expect(drop(rect(a1).midX, rect(a1).minY - 5, [a2]) == .before(a1))
        #expect(drop(rect(a1).midX, rect(a1).maxY + 5, [a2]) == .after(a1))
        // Where its first child would stand.
        #expect(drop(rect(b).maxX + 90, rect(b).midY, [a]) == .onto(b))
        // Not on itself, and not on what is below it.
        #expect(drop(rect(a1).midX, rect(a1).midY, [a])?.box != a1)
        #expect(drop(rect(b).midX, rect(b).maxY + 2000, [a1]) == nil)
        #expect(drop(rect(map.middle.id).midX, rect(map.middle.id).midY, [a1]) == .onto(map.middle.id))
    }

    @Test func droppingChangesTheOrder() {
        var (map, a, b, a1, a2) = small()
        map.drop([a2], .before(a1))
        #expect(titles(map, below: a) == ["REINFORCE", "Log trick"])
        map.drop([a2], .after(a1))
        #expect(titles(map, below: a) == ["Log trick", "REINFORCE"])
        map.drop([a2], .after(a))
        #expect(titles(map, below: map.middle.id) == ["Gradient", "REINFORCE", "Baselines"])
        map.drop([a1], .onto(b))
        #expect(titles(map, below: b) == ["Log trick"])
        // Behind itself nothing changes.
        map.drop([a, a2], .after(a2))
        #expect(map.boxes.count == 5)
    }

    // MARK: What is written beside a box

    @Test func writingBelongsToTheNearestBox() {
        let a = UUID(), b = UUID()
        let boxes = [a: CGRect(x: 0, y: 0, width: 200, height: 100), b: CGRect(x: 600, y: 0, width: 200, height: 100)]
        let things = [
            // Three strokes of one word: only the first is nearer to a.
            CGRect(x: 380, y: 20, width: 18, height: 30), CGRect(x: 405, y: 20, width: 30, height: 30), CGRect(x: 440, y: 20, width: 40, height: 30),
            CGRect(x: 20, y: 110, width: 60, height: 20), CGRect(x: 50, y: 2000, width: 60, height: 20),
        ]
        #expect(MapNeighbours.owners(of: things, boxes: boxes) == [b, b, b, a, nil])
        #expect(MapNeighbours.owners(of: things, boxes: [:]) == [nil, nil, nil, nil, nil])
    }

    @Test func longBranchesLieBelowShortOnes() {
        var map = MindMap(title: "Middle", center: .zero)
        for number in 0..<5 { map.add(MapBox(title: "\(number)"), under: map.middle.id) }
        let plan = MapPlan(map, sizes: same(map))
        // The farthest two are the first and the last one.
        let ends = plan.branches.map { abs($0.points.last?.y ?? 0) }
        #expect(ends == ends.sorted(by: >))
        #expect(plan.branches.count == 5)
    }

    @Test func lineGoesAroundABoxInItsWay() {
        let from = CGRect(x: 0, y: 0, width: 200, height: 60), to = CGRect(x: 0, y: 400, width: 200, height: 60)
        let between = CGRect(x: 0, y: 180, width: 200, height: 80)
        #expect(MapCurve(from: from, to: to) == MapCurve(from: from, to: to, around: [CGRect(x: 2000, y: 0, width: 100, height: 100)]))
        let around = MapCurve(from: from, to: to, around: [between])
        #expect(!between.contains(around.middle))
        // The words have room too.
        #expect(!between.intersects(CGRect(x: around.middle.x - 50, y: around.middle.y - 14, width: 100, height: 28)))
        // It still starts and ends at the two boxes.
        #expect(from.insetBy(dx: -1, dy: -1).contains(around.start))
        #expect(to.insetBy(dx: -1, dy: -1).contains(around.end))
    }

    // MARK: The map of a lecture

    private func slides(_ document: UUID, _ page: Int = 0) -> PageItem.Source {
        PageItem.Source(subject: "RL", file: "/05.pdf", name: "05", page: page, sheet: nil, rect: .zero, document: document)
    }

    @Test func topicsBecomeBoxesWithTheirCards() {
        let id = UUID(), source = slides(id)
        var map = MindMap(title: "05", center: .zero)
        map.add([
            .init(title: "Basics", pages: [], below: [.init(title: "Objective", pages: [3, 4]), .init(title: "Gradient", pages: [5])]),
            .init(title: "Baselines", pages: [8, 9]),
        ], of: source, cards: [3: [1, 2], 4: [2, 3], 5: [4], 30: [9]])
        #expect(map.children(of: map.middle.id).map(\.title) == ["Basics", "Baselines"])
        let basics = map.children(of: map.middle.id)[0]
        // The section itself starts where its first topic does.
        #expect(basics.slide?.page == 3)
        #expect(basics.cards.isEmpty)
        let below = map.children(of: basics.id)
        #expect(below.map(\.title) == ["Objective", "Gradient"])
        #expect(below[0].cards == [1, 2, 3])
        #expect(below[1].cards == [4])
        #expect(below[1].slide?.document == id)
    }

    @Test func cardsFindTheBoxOfTheirPage() {
        let id = UUID(), source = slides(id)
        var map = MindMap(title: "05", center: .zero)
        map.add([.init(title: "Objective", pages: [3, 4]), .init(title: "Baselines", pages: [8, 9])], of: source)
        let title = { (page: Int) in "Page \(page + 1)" }
        map.put([4: [1], 9: [2, 3], 8: [2], 1: [7], 40: [8], 41: [9]], of: source, title: title)
        let boxes = map.children(of: map.middle.id)
        #expect(boxes.map(\.title) == ["Objective", "Baselines", "Page 2", "Page 41", "Page 42"])
        #expect(boxes.map(\.cards) == [[1], [2, 3], [7], [8], [9]])
        // Again changes nothing.
        let before = map
        map.put([4: [1], 40: [8]], of: source, title: title)
        #expect(map == before)
        // Slides of another lecture have no box here.
        #expect(map.home(of: 4, in: slides(UUID()), title: title) == nil)
        #expect(map.parent(for: slides(UUID(), 4)) == map.middle.id)
        #expect(map[map.parent(for: slides(id, 9))]?.title == "Baselines")
    }

    @Test func mapKeepsItsLectureOnDisk() throws {
        var map = MindMap(title: "05", center: .zero)
        map.about = slides(UUID())
        let read = try JSONDecoder().decode(MindMap.self, from: try JSONEncoder().encode(map))
        #expect(read == map)
    }

    // MARK: Test mode

    /// Three boxes with something in them, one line with words.
    private func filled() -> (map: MindMap, a: UUID, b: UUID, a1: UUID) {
        var (map, a, b, a1, _) = small()
        map.change(a) { $0.parts = [MapPart(.words(TypedText(plain: "the expected return over all paths")))] }
        map.change(b) { $0.parts = [MapPart(.formula(tex: "b(s)", file: "formula-1.pdf"))] }
        map.change(a1) { $0.parts = [MapPart(.words(TypedText(plain: ""))), MapPart(.writing(file: "writing-1.ink"))] }
        map.connect(a, b)
        map.lines[0].words = "uses"
        return (map, a, b, a1)
    }

    @Test func testAsksOnlyBoxesWithSomethingInThem() {
        let (map, a, b, a1) = filled()
        let test = MapTest(of: map)
        #expect(test.asked == [a, b, a1])
        #expect(test.covered == [a, b, a1, map.lines[0].id])
        #expect(test.opened == 0)
        #expect(MapTest(of: MindMap(title: "Empty", center: .zero)).asked.isEmpty)
        #expect(MapTest(of: nil).asked.isEmpty)
    }

    @Test func testCountsAndEndsByItself() {
        let (map, a, b, a1) = filled()
        var test = MapTest(of: map)
        test.open(map.middle.id)
        #expect(test.open == nil)
        test.answer(true)
        #expect(test.knew.isEmpty)
        test.open(a)
        #expect(test.open == a)
        #expect(test.opened == 1)
        test.answer(true)
        test.open(b)
        test.answer(false)
        #expect(!test.isOver)
        test.open(a1)
        test.answer(true)
        #expect(test.isOver)
        #expect(test.known == 2)
        #expect(test.missed(on: map).map(\.id) == [b])
        // Everything is readable again once it is over.
        #expect(test.covers(on: map).isEmpty)
        #expect(test.shown(map.lines[0]).words == "uses")
    }

    @Test func testWithoutAnAnswerIsNotKnown() {
        let (map, a, b, a1) = filled()
        var test = MapTest(of: map)
        test.open(a)
        test.open(b)
        test.answer(true)
        test.isOver = true
        #expect(test.known == 1)
        #expect(Set(test.missed(on: map).map(\.id)) == [a, a1])
        let again = MapTest(of: map, only: [a, a1])
        #expect(again.asked == [a, a1])
        #expect(again.covered == [a, a1])
    }

    @Test func testHintsAndLines() {
        let (map, a, b, a1) = filled()
        var test = MapTest(of: map)
        #expect(test.shown(map.lines[0]).words == "?")
        test.covered.remove(map.lines[0].id)
        #expect(test.shown(map.lines[0]).words == "uses")
        #expect(test.asked.count == 3)
        #expect(test.opened == 0)
        test.showsHints = true
        let covers = test.covers(on: map)
        #expect(covers[a] == "the expected return …")
        #expect(covers[b] == L("A formula"))
        // Words that are empty give no hint.
        #expect(covers[a1] == L("My writing"))
        #expect(covers.count == 3)
    }

    @Test func hintOfTwoWordsDoesNotGiveItAway() {
        var box = MapBox(title: "x")
        box.parts = [MapPart(.words(TypedText(plain: "log trick")))]
        #expect(box.hint == "log …")
    }
}
