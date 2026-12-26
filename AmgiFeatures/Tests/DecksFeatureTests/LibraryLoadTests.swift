//
//  LibraryLoadTests.swift
//  DecksFeatureTests
//
//  Created by Vladimir Gusev on 02.09.2026.
//

import AppShared
import UI
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import XCTest
@testable import DecksFeature

/// Regression guard for the deck-list load — the action `AppSignpost` marks
/// as `LibraryLoad`, and the most expensive thing on the launch path.
///
/// Measured on a real 1,258-card / 38-deck / 14,777-revlog collection
/// (iPhone 17 Pro simulator, Release): 145 ms for the tree. A trace proves
/// that today; this keeps it proven.
///
/// XCTest, not Swift Testing, deliberately: `measure(metrics:)` and the
/// `XCTClockMetric` / `XCTMemoryMetric` types have no Swift Testing
/// equivalent. The rest of the package's suites stay on Swift Testing.
///
/// These measure *assembly*, not the engine: the clients are stubbed, so a
/// regression here means the Swift-side mapping or state construction got
/// slower — not that the Rust backend did. Record a
/// baseline in Xcode (the diamond next to the test) for the numbers to be
/// enforced rather than merely reported.
final class LibraryLoadTests: XCTestCase {

    // MARK: - Fixtures

    /// Shaped like the collection the profile was taken against: 7 top-level
    /// decks, 38 nodes in total, realistic due counts.
    private static func deckTree() -> [DeckTreeNode] {
        var nextID: Int64 = 1
        func node(_ name: String, parent: String?, children: [DeckTreeNode] = []) -> DeckTreeNode {
            defer { nextID += 1 }
            let full = parent.map { "\($0)::\(name)" } ?? name
            return DeckTreeNode(
                id: DeckID(nextID),
                name: name,
                fullName: full,
                counts: DeckCounts(newCount: 20, learnCount: 35, reviewCount: 72),
                isFiltered: false,
                children: children
            )
        }
        // 7 parents with 4 + 8 + 1 + 1 + 4 + 0 + 0 subdecks = 31 children.
        let subdeckCounts = [4, 8, 1, 1, 4, 0, 0]
        return zip(
            ["ComputerScience", "English", "Books", "Music", "Français", "Español", "Filtered"],
            subdeckCounts
        ).map { name, count in
            node(name, parent: nil, children: (0..<count).map { node("sub\($0)", parent: name) })
        }
    }

    @MainActor
    private static func makeModel() -> LibraryModel {
        let tree = deckTree()
        var deckClient = DeckClient()
        deckClient.fetchTree = { tree }
        return withDependencies {
            $0.deckClient = deckClient
            $0.statsClient.fetchGraphs = { _, _ in throw CancellationError() }
        } operation: {
            // Built *inside* the scope, not while assembling DependencyValues:
            // `@Dependency` captures the ambient context when the property
            // wrapper initializes, so a store constructed in the `$0` closure
            // would capture the live deck client and fetch from the real
            // backend.
            let store = CollectionStore()
            return withDependencies {
                $0.collectionStore = store
            } operation: {
                LibraryModel()
            }
        }
    }

    // MARK: - Measurements

    /// The tree fetch and row mapping.
    func testLibraryLoadPerformance() {
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            let loaded = expectation(description: "deck list loaded")
            Task { @MainActor in
                await Self.makeModel().load()
                loaded.fulfill()
            }
            // Pumps the main run loop, so the MainActor work above proceeds.
            wait(for: [loaded], timeout: 30)
        }
    }

    // MARK: - Correctness

    /// The measurement above is worthless if the fixture silently stops
    /// producing a loaded state — a thrown error would "measure" the failure
    /// path instead.
    @MainActor
    func testFixtureActuallyLoads() async {
        let model = Self.makeModel()
        await model.load()
        XCTAssertEqual(model.phase, .loaded)
        XCTAssertEqual(model.decks.count, 7, "top-level decks")
        XCTAssertEqual(model.deck(model.decks[1].children[2].id)?.name, "sub2")
    }

    /// The nearest exam comes first, and one that is over counts like none.
    @MainActor
    func testTheDeckWithTheNearestExamBegins() async {
        let model = Self.makeModel()
        await model.load()
        let now = Date(timeIntervalSince1970: 1_000_000)
        let exams = ["Books": now + 900, "Music": now + 300, "English": now - 60]
        let due = model.due(exam: { exams[$0.name] }, now: now)
        XCTAssertEqual(due.map(\.name), ["Music", "Books", "ComputerScience", "English", "Français", "Español", "Filtered"])
        XCTAssertEqual(model.cards, 7 * 127)
    }

    /// A formula in its written form says nothing on a small card.
    func testAPileShowsAQuestionThatIsEasyToRead() {
        let long = String(repeating: "word ", count: 30)
        XCTAssertEqual(PileFront.pick(from: [#"What is \(x^2\)?"#, long, "What is a grasp?"]), "What is a grasp?")
        XCTAssertEqual(PileFront.pick(from: ["[$]x[/$]", long]), long)
        XCTAssertNil(PileFront.pick(from: [#"\(x\)"#]))
    }
}
