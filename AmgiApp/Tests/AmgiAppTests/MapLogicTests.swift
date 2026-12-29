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

    @Test func findingLooksIntoTheBoxes() throws {
        var (map, a, _, a1, _) = small()
        map.change(a1) { $0.parts = [MapPart(.formula(tex: "\\nabla \\log p", file: "x.pdf"))] }
        map.setFolded(true, [a])
        func find(_ words: String) throws -> [UUID?] {
            let query = try #require(SearchQuery(words))
            var index = WritingIndex()
            index.map = map
            return index.searchable.filter { query.score($0.texts[0]) != nil }.map(\.box)
        }
        #expect(try find("log") == [a1])
        #expect(try find("GRADIENT").count == 2)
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
            #expect((middle.midX - 6000).magnitude < 0.01 && (middle.midY - 6000).magnitude < 0.01)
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
            var sizes = sizes(map, &dice)
            for box in map.boxes where dice.roll(3) == 0 { sizes[box.id]?.words = CGSize(width: CGFloat(50 + dice.roll(260)), height: 26) }
            let plan = MapPlan(map, sizes: sizes)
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
            // The words of a line stand on no box, and not on each other.
            let words = Array(plan.words.values)
            #expect(words.allSatisfy { place in !all.contains { $0.rect.intersects(place) } }, "Round \(round), \(map.shape)")
            #expect(words.enumerated().allSatisfy { number, place in !words[(number + 1)...].contains(where: place.intersects) }, "Round \(round), \(map.shape)")
        }
    }

    @Test func theWordsOfALineStayWithTheTwoBoxes() throws {
        var (map, a, b, a1, a2) = small()
        map.name(line: a1, "uses")
        map.name(line: b, "")
        #expect(map.line(a1)?.words == "uses" && map.line(a1)?.from == a && map.line(b)?.words == "" && map.line(map.middle.id) == nil)
        let copy = try JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(map))
        #expect(copy == map)
        // Only that branch needs more room.
        var sizes = same(map)
        let before = MapPlan(map, sizes: sizes)
        sizes[a1]?.words = CGSize(width: 150, height: 26)
        let plan = MapPlan(map, sizes: sizes)
        #expect(plan.words.count == 1 && plan.rects[b]?.minX == before.rects[b]?.minX)
        #expect(try #require(plan.rects[a1]).minX > #require(before.rects[a1]).minX && plan.rects[a1]?.minX == plan.rects[a2]?.minX)
        // Below another box they would say something wrong.
        map.move([a1], under: b)
        #expect(map[a1]?.lineWords == nil)
        map.name(line: a2, "is a")
        map.cut(above: a2)
        #expect(map[a2]?.lineWords == nil && map.line(a2) == nil)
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

    // MARK: As a list

    /// A (B (C), D), E
    private func outline() -> (map: MindMap, ids: [String: UUID]) {
        var map = MindMap(title: "Map", center: .zero), ids: [String: UUID] = [:]
        ids["Map"] = map.middle.id
        for (name, parent) in [("A", "Map"), ("B", "A"), ("C", "B"), ("D", "A"), ("E", "Map")] {
            ids[name] = map.add(MapBox(title: name), under: ids[parent] ?? map.middle.id)
        }
        return (map, ids)
    }

    /// Such as "Map A -B --C": one "-" for each level below the first.
    private func lines(_ map: MindMap) -> String {
        map.rows().map { String(repeating: "-", count: max($0.level - 1, 0)) + $0.box.title }.joined(separator: " ")
    }

    @Test func linesGoRightAndLeft() throws {
        var (map, ids) = outline()
        let a = try #require(ids["A"]), b = try #require(ids["B"]), c = try #require(ids["C"]), d = try #require(ids["D"]), e = try #require(ids["E"])
        #expect(lines(map) == "Map A -B --C -D E")
        #expect(!map.canIndent(b) && map.canIndent(d) && map.canIndent(e) && !map.canIndent(map.middle.id))
        map.indent(d)
        #expect(lines(map) == "Map A -B --C --D E")
        map.outdent(d)
        #expect(lines(map) == "Map A -B --C -D E")
        // It comes right behind the box it was below, with all of its own.
        map.outdent(b)
        #expect(lines(map) == "Map A -D B -C E")
        #expect(!map.canOutdent(b) && !map.canOutdent(a) && !map.canOutdent(map.middle.id) && map.canOutdent(c))
        map.outdent(b)
        #expect(lines(map) == "Map A -D B -C E")
        // Below a folded box it would be gone, so that opens.
        map.setFolded(true, [b])
        map.indent(e)
        #expect(lines(map) == "Map A -D B -C -E")
    }

    @Test func linesGoUpAndDown() throws {
        var (map, ids) = outline()
        let a = try #require(ids["A"]), b = try #require(ids["B"]), e = try #require(ids["E"])
        #expect(!map.canStep(a, -1) && map.canStep(a, 1) && !map.canStep(e, 1) && !map.canStep(map.middle.id, 1))
        map.step(a, 1)
        #expect(lines(map) == "Map E A -B --C -D")
        map.step(b, 1)
        #expect(lines(map) == "Map E A -D -B --C")
        map.step(b, -1)
        map.step(a, -1)
        #expect(lines(map) == "Map A -B --C -D E")
        map.step(a, -1)
        #expect(lines(map) == "Map A -B --C -D E")
    }

    @Test func aNewLineComesRightAfter() throws {
        func after(_ name: String, folded: Bool = false) throws -> String {
            var (map, ids) = outline()
            let id = try #require(ids[name])
            if folded { map.setFolded(true, [id]) }
            let new = map.addLine(after: id)
            map.change(new) { $0.title = "+" }
            return lines(map)
        }
        let results = [try after("Map"), try after("A"), try after("C"), try after("D"), try after("E"), try after("B", folded: true)]
        #expect(results == [
            "Map + A -B --C -D E", "Map A -+ -B --C -D E", "Map A -B --C --+ -D E", "Map A -B --C -D -+ E", "Map A -B --C -D E +",
            "Map A -B -+ -D E",
        ])
    }

    @Test func aDraggedLineTakesTheLevelThere() throws {
        func dragged(_ name: String, _ place: Int) throws -> String {
            var (map, ids) = outline()
            map.drag(try #require(ids[name]), to: place)
            return lines(map)
        }
        // Places: 0 Map, 1 A, 2 B, 3 C, 4 D, 5 E, 6 the end.
        let results = [
            try dragged("E", 1), try dragged("E", 2), try dragged("E", 3), try dragged("E", 4), try dragged("E", 5), try dragged("E", 6),
            try dragged("A", 6), try dragged("B", 6), try dragged("D", 2), try dragged("D", 1), try dragged("B", 5), try dragged("A", 3),
            try dragged("E", 0), try dragged("Map", 3),
        ]
        #expect(results == [
            "Map E A -B --C -D", "Map A -E -B --C -D", "Map A -B --E --C -D", "Map A -B --C --E -D", "Map A -B --C -D E", "Map A -B --C -D E",
            "Map E A -B --C -D", "Map A -D E B -C", "Map A -D -B --C E", "Map D A -B --C E", "Map A -D -B --C E", "Map A -B --C -D E",
            "Map A -B --C -D E", "Map A -B --C -D E",
        ])
    }

    @Test func theListCanShowOnlySome() {
        var box = MapBox(title: "A")
        box.parent = UUID()
        #expect(MapFilter.allCases.filter { $0.fits(box, nil) } == [.all, .noCards])
        box.cards = [1]
        #expect(MapFilter.allCases.filter { $0.fits(box, .missed) } == [.all, .missed])
        #expect(MapFilter.allCases.filter { $0.fits(box, .new) } == [.all, .new])
        #expect(MapFilter.allCases.filter { $0.fits(MapBox(title: "Map"), nil) } == [.all])
    }

    // MARK: As a wall

    @Test func theWallSortsTheBoxes() throws {
        var (map, ids) = outline()
        let a = try #require(ids["A"]), b = try #require(ids["B"]), c = try #require(ids["C"]), d = try #require(ids["D"]), e = try #require(ids["E"])
        let known: [UUID: MapKnown] = [b: .safe, c: .missed, d: .missed]
        func shown(_ sorting: MapWall.Sorting) -> [String] {
            MapWall.columns(of: map, by: sorting, known: known).map { $0.boxes.map(\.title).joined() }
        }
        #expect(shown(.known) == ["CD", "B", "AE"])
        #expect(MapWall.columns(of: map, by: .known, known: known).map(\.id) == [.known(.missed), .known(.safe), .noCards])
        #expect(shown(.topic) == ["ABCD", "E"])
        #expect(shown(.lecture) == ["ABCDE"])
        map.change(b) { $0.slide = self.slides(UUID(), 3) }
        #expect(MapWall.columns(of: map, by: .lecture, known: known).map(\.id) == [.lecture("05"), .noLecture])
        let tint = map.tint(of: a), other = map.tint(of: e)
        #expect(tint != other)
        #expect(MapWall.columns(of: map, by: .colour, known: known).count == 2)

        // To another column by hand.
        #expect(!map.canPut(a, in: .topic(a)) && !map.canPut(b, in: .topic(a)) && map.canPut(c, in: .topic(a)) && map.canPut(b, in: .topic(e)))
        #expect(!map.canPut(b, in: .known(.new)) && !map.canPut(b, in: .colour(tint)) && map.canPut(b, in: .colour(other)))
        map.put(b, in: .topic(e))
        #expect(lines(map) == "Map A -D E -B --C")
        map.put(d, in: .colour(other))
        #expect(map.tint(of: d) == other)
        map.put(d, in: .known(.new))
        #expect(lines(map) == "Map A -D E -B --C")
    }

    // MARK: Maps in maps

    @Test func aBranchCanBeAMapOfItsOwn() throws {
        var (map, ids) = outline()
        let a = try #require(ids["A"]), b = try #require(ids["B"]), c = try #require(ids["C"]), e = try #require(ids["E"])
        map.connect(b, c)
        map.connect(c, e)
        map.change(c) { $0.tucked = MapBox.Tucked(ink: "writing-1.ink") }
        let own = map.own(a, center: CGPoint(x: 7, y: 8)).untucked
        #expect(lines(own) == "A B -C D")
        #expect(own.center == CGPoint(x: 7, y: 8))
        // Only the line that stays inside comes along.
        #expect(own.lines.count == 1)
        #expect(own[c]?.tucked == nil)
        #expect(own[b]?.colourName == map.tint(of: a).rawValue)
        #expect(own[c]?.colourName == nil)

        let source = slides(UUID())
        map.put(source, in: a, withoutBranch: true)
        #expect(lines(map) == "Map A E")
        #expect(map.lines.isEmpty)
        #expect(map[a]?.inside == source)
        #expect(try JSONDecoder().decode(MindMap.self, from: try JSONEncoder().encode(map)) == map)
        map.put(nil, in: a, withoutBranch: false)
        #expect(map[a].map(map.holdsMap) == false)
    }

    @Test func thePreviewShowsEveryBox() throws {
        var (map, ids) = outline()
        let preview = MapPreview(map)
        #expect(preview.count == 5)
        #expect(preview.shapes.count == 6)
        #expect(preview.shapes.count(where: \.isMiddle) == 1)
        #expect(preview.branches.count >= 2)
        #expect(preview.shapes.allSatisfy { preview.area.insetBy(dx: -1, dy: -1).intersects($0.rect) })
        map.setFolded(true, [try #require(ids["A"])])
        // It still says how many there are.
        #expect(MapPreview(map).shapes.count == 3)
        #expect(MapPreview(map).count == 5)
    }

    @Test func theMapOfAFolderHasAllLectures() {
        func lecture(_ name: String, _ folder: String = "") -> FolderLecture {
            var source = slides(UUID())
            source.file = folder + "/" + name + ".pdf"
            source.name = name
            return FolderLecture(file: SubjectFile(url: URL(filePath: "/tmp/\(name).pdf"), folder: folder), source: source)
        }
        let first = [lecture("01"), lecture("02"), lecture("Sheet 1", "Exercises/Week 1")]
        var map = MindMap(title: "RL", center: .zero)
        map.isOfFolder = true
        map.add(first)
        #expect(lines(map) == "RL 01 02 Exercises › Week 1 -Sheet 1")
        #expect(map.boxes.count(where: map.holdsMap) == 3)
        #expect(map.missing(first).isEmpty)
        // One that got another name is not new.
        var renamed = first[1]
        renamed.source.file = "/02 b.pdf"
        #expect(map.missing([renamed]).isEmpty)
        let more = [lecture("03"), lecture("Sheet 2", "Exercises/Week 1")]
        #expect(map.missing(first + more).map(\.source.name) == ["03", "Sheet 2"])
        map.add([more[1]])
        #expect(lines(map) == "RL 01 02 Exercises › Week 1 -Sheet 1 -Sheet 2")
        // All in one folder need no box for it.
        var flat = MindMap(title: "RL", center: .zero)
        flat.add([lecture("01", "Lectures"), lecture("02", "Lectures")])
        #expect(lines(flat) == "RL 01 02")
    }

    // MARK: Other map apps

    @Test func aMapGoesToAnotherAppAndBack() throws {
        var (map, ids) = outline()
        let b = try #require(ids["B"])
        map.change(b) {
            $0.title = "x < y & \"z\""
            $0.parts = [MapPart(.words(TypedText(lines: [.init(parts: [.init(text: "one")]), .init(parts: [.init(text: "two")])])))]
        }
        let text = MapText.opml(map)
        #expect(text.contains("<outline text=\"x &lt; y &amp; &quot;z&quot;\" _note=\"one&#10;two\">"))
        let read = try #require(MapReader.map(from: Data(text.utf8), name: "file", center: CGPoint(x: 1, y: 2)))
        #expect(lines(read) == lines(map))
        #expect(read.center == CGPoint(x: 1, y: 2))
        #expect(read.boxes.first { $0.parts.contains { $0.words.contains("two") } }?.title == "x < y & \"z\"")
    }

    @Test func filesOfOtherAppsBecomeMaps() throws {
        func read(_ body: String) -> MindMap? {
            MapReader.map(from: Data("<opml version=\"1.0\"><head><title>My Map</title></head><body>\(body)</body></opml>".utf8), name: "file", center: .zero)
        }
        // Several boxes at the top: the name of the file is the middle.
        let several = try #require(read("<outline text=\"A\"/><outline title=\"B\"><outline text=\"C\nD\"/></outline>"))
        #expect(lines(several) == "My Map A B -C D")
        #expect(read("") == nil)
        #expect(read("<outline text=\"A\">") == nil)
        #expect(MapReader.map(from: Data("no map".utf8), name: "file", center: .zero) == nil)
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
        #expect(test.covered == [a, b, a1])
        #expect(test.silent == [map.lines[0].id])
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
        #expect(test.words(of: map.lines[0].id, "uses") == "uses")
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
        #expect(again.covered == [a, a1] && again.silent.isEmpty)
    }

    @Test func testHintsAndLines() {
        var (map, a, b, a1) = filled()
        map.name(line: a1, "is a")
        var test = MapTest(of: map)
        // The box and the line that leads to it are two questions.
        for line in [map.lines[0].id, a1] {
            #expect(test.words(of: line, "uses") == "?")
            test.open(line: line)
            #expect(test.words(of: line, "uses") == "uses")
        }
        #expect(test.covered.contains(a1))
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

    /// Otherwise there would be a covered box, and nothing says what is asked.
    @Test func aBoxWithoutANameGivesItsFirstWords() {
        var map = MindMap(title: "Middle", on: .board()), box = MapBox(title: "")
        box.parts = [MapPart(.words(TypedText(plain: "the expected return from here on")))]
        let id = map.add(box, under: map.middle.id), test = MapTest(of: map)
        #expect(!test.showsHints)
        #expect(test.covers(on: map)[id] == "the expected return …")
    }

    @Test func aNewMapHasWarmPaper() {
        #expect(NotebookKind.map.paper.pages.map(\.paper.tint) == [.cream])
        #expect(NotebookKind.map.paper.paper.pattern == .dots)
        #expect(NotebookKind.board.paper.pages.map(\.paper.tint) == [.white])
    }

    @Test func hintOfTwoWordsDoesNotGiveItAway() {
        var box = MapBox(title: "x")
        box.parts = [MapPart(.words(TypedText(plain: "log trick")))]
        #expect(box.hint == "log …")
    }
}
