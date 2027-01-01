//
//  WritingPreviewTests.swift
//  AmgiAppTests
//

import AnkiClients
import CoreGraphics
import Dependencies
import Foundation
@testable import Handwriting
import PencilKit
@testable import SubjectsFeature
import SwiftUI
import Testing
import Theme
import UIKit

/// How the app reads an equation, shown below it before it becomes type.
@Suite("The small preview", .serialized)
@MainActor
struct WritingPreviewTests {
    private func ink(_ numbers: Range<Int>) -> [InkStroke] {
        numbers.compactMap { InkStroke(points: [CGPoint(x: 20 * $0, y: 0), CGPoint(x: 20 * $0 + 10, y: 30)]) }
    }

    private func line(_ signs: [String], _ numbers: Range<Int>, unsure: Set<Int> = []) -> ReadLine {
        ReadLine(strokes: ink(numbers), kind: .formula, signs: signs.enumerated().map { ReadSign($1, sureness: unsure.contains($0) ? 0.4 : 1) })
    }

    @Test func aChosenSignStaysWhenMoreIsWritten() throws {
        var fixes = SignFixes()
        let chosen = fixes.choose("\\gamma", at: 2, in: line(["V", "=", "y", "x"], 0..<8))
        let new = try #require(chosen)
        #expect(new.signs.map(\.text) == ["V", "=", "\\gamma", "x"])
        #expect(new.signs[2].choices.contains("y"), "It can be changed back")
        let more = fixes.applied(to: [line(["V", "=", "y", "x", "+", "y"], 0..<12)])
        #expect(more[0].signs.map(\.text) == ["V", "=", "\\gamma", "x", "+", "y"])
        let before = fixes.applied(to: [line(["Q", "+", "V", "=", "y", "x"], 0..<12)])
        #expect(before[0].signs.map(\.text) == ["Q", "+", "V", "=", "\\gamma", "x"])
        let learned = fixes.applied(to: [line(["V", "=", "\\gamma", "x", "+", "y"], 0..<12)])
        #expect(learned[0].signs.map(\.text) == ["V", "=", "\\gamma", "x", "+", "y"], "The reader has it right by now, and the y is another one")
        let unsure = fixes.applied(to: [line(["V", "=", "\\gamma", "x"], 0..<8, unsure: [2])])
        #expect(unsure[0].signs[2].text == "\\gamma" && !unsure[0].isUnsure, "Nobody is asked twice about the same sign")
        let other = fixes.applied(to: [line(["V", "=", "y", "x"], 100..<108)])
        #expect(other[0].signs.map(\.text) == ["V", "=", "y", "x"], "Another line is not changed")
    }

    @Test func itLiesBelowTheWritingOrAboveIt() {
        let room = CGRect(x: 0, y: 100, width: 800, height: 600), size = CGSize(width: 200, height: 80)
        #expect(PreviewView.origin(of: size, below: CGRect(x: 50, y: 200, width: 300, height: 60), in: room) == CGPoint(x: 50, y: 270))
        #expect(PreviewView.origin(of: size, below: CGRect(x: 50, y: 620, width: 300, height: 60), in: room) == CGPoint(x: 50, y: 530))
        #expect(PreviewView.origin(of: size, below: CGRect(x: 750, y: 200, width: 300, height: 60), in: room).x == 590, "Never beyond the edge")
    }

    @Test func aFingerFindsTheNearestSign() {
        let signs = [
            (sign: WritingPreview.Sign(row: 0, place: 0), rect: CGRect(x: 0, y: 0, width: 20, height: 30)),
            (sign: WritingPreview.Sign(row: 0, place: 2), rect: CGRect(x: 24, y: 0, width: 8, height: 10)),
        ]
        #expect(PreviewView.nearest(to: CGPoint(x: 5, y: 10), among: signs)?.place == 0)
        #expect(PreviewView.nearest(to: CGPoint(x: 30, y: 4), among: signs)?.place == 2)
        #expect(PreviewView.nearest(to: CGPoint(x: 90, y: 4), among: signs) == nil)
    }

    @Test func aSketchIsNoEquation() {
        #expect(WritingPreview.isEquation(line(["x"], 0..<4), isWriting: true))
        #expect(!WritingPreview.isEquation(line(["x"], 0..<4), isWriting: false), "On empty paper that can be a tick")
        #expect(WritingPreview.isEquation(line(["V", "=", "y", "x"], 0..<8, unsure: [2]), isWriting: true))
        #expect(!WritingPreview.isEquation(line(["V", "=", "y", "x"], 0..<8, unsure: [2]), isWriting: false))
        #expect(!WritingPreview.isEquation(line(["V", "=", "y", "x"], 0..<8, unsure: [0, 1, 2]), isWriting: true))
    }

    /// The whole way, with the page that draws the formulas.
    @Test func aTapChangesASign() async throws {
        let defaults = try #require(UserDefaults(suiteName: "preview-\(UUID().uuidString)"))
        let folder = FileManager.default.temporaryDirectory.appending(path: "preview-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let pictures = FormulaPage()
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        withDependencies { $0.mediaClient.folderURL = { nil } } operation: {
            window.rootViewController = UIHostingController(rootView: FormulaWebView(page: pictures))
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
        }
        defer { window.isHidden = true }
        for _ in 0..<300 where !pictures.isReady { try await Task.sleep(for: .milliseconds(100)) }
        let preview = WritingPreview(defaults: defaults, learned: LearnedStore(folder: folder)), tools = WritingTools(defaults: defaults)
        preview.tools = tools
        var changed: [Int] = []
        var accepted: (Int, Set<PKStroke.Mark>)?
        preview.onChange = { changed.append($0) }
        preview.onAccept = { accepted = ($0, $1) }
        let equation = line(["V", "=", "y", "x", "+", "1"], 0..<12)
        await preview.show([equation], marks: [], area: CGRect(x: 100, y: 100, width: 300, height: 40), on: 0, with: pictures)
        let shown = try #require(preview.shown)
        #expect(Set(shown.rows[0].places.keys) == [0, 1, 2, 3, 4, 5], "Every sign can be touched")
        #expect(shown.rows[0].places.values.allSatisfy { $0.width > 1 && $0.height > 1 })

        let view = PreviewView(preview)
        view.show(shown, area: shown.area, in: CGRect(x: 0, y: 0, width: 600, height: 400), accent: .systemBlue, paper: .white)
        preview.hit = { view.hit($0) }
        let acceptButton = try #require(view.subviews.compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "preview.accept" })
        #expect(!acceptButton.isHidden)
        #expect(view.frame.minY == 150 && view.frame.width < 400)
        let place = try #require(shown.rows[0].places[2])
        let point = CGPoint(x: view.frame.minX + PreviewView.padding + place.midX, y: view.frame.minY + PreviewView.padding + place.midY)
        #expect(preview.touch(at: point, on: 0))
        #expect(preview.openSign?.text == "y" && preview.choices.contains("\\gamma"))
        #expect(preview.covers(point, on: 0) && preview.touch(at: point, on: 0) && preview.openSign?.text == "y", "The dot of a drawing finger is no second tap")
        #expect(tools.isHeld, "Nothing becomes type while someone chooses")

        preview.choose("\\gamma")
        #expect(!tools.isHeld && preview.changes == 1)
        #expect(changed == [0], "The writing is read again")
        let fixed = preview.fixes.applied(to: [equation])
        #expect(fixed[0].signs[2].text == "\\gamma")
        await preview.show(fixed, marks: [], area: shown.area, on: 0, with: pictures)
        #expect(preview.shown?.rows[0].line.signs.map(\.text) == ["V", "=", "\\gamma", "x", "+", "1"])
        #expect(preview.shown != shown && preview.open == nil)

        let current = try #require(preview.shown)
        view.show(current, area: current.area, in: CGRect(x: 0, y: 0, width: 600, height: 400), accent: .systemBlue, paper: .white)
        let currentAcceptButton = try #require(view.subviews.compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "preview.accept" })
        currentAcceptButton.sendActions(for: .touchUpInside)
        #expect(accepted?.0 == 0 && accepted?.1.isEmpty == true)
        #expect(preview.shown == nil)

        // A touch beside it means something else.
        #expect(!preview.touch(at: CGPoint(x: 5, y: 5), on: 0))
        #expect(preview.shown == nil)
    }

    @Test func wordsNeedNoPreview() async throws {
        let defaults = try #require(UserDefaults(suiteName: "preview-\(UUID().uuidString)"))
        let preview = WritingPreview(defaults: defaults)
        await preview.show([ReadLine(strokes: ink(0..<4), words: "Bellman")], marks: [], area: .zero, on: 0, with: FormulaPage())
        #expect(preview.shown == nil)
        defaults.set(false, forKey: ReaderSettings.Keys.preview)
        #expect(!preview.isOn)
    }

    @Test func cardFormulaSuggestionsCanBeDisabled() {
        let defaults = UserDefaults.standard, key = ReaderSettings.Keys.cardFormulaSuggestions
        let oldValue = defaults.object(forKey: key)
        defer {
            if let oldValue { defaults.set(oldValue, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        defaults.removeObject(forKey: key)
        #expect(ReaderSettings.suggestsCardFormulas)
        defaults.set(false, forKey: key)
        #expect(!ReaderSettings.suggestsCardFormulas)
    }
}
