//
//  MemoryMapTests.swift
//  AmgiAppTests
//

import Foundation
@testable import SubjectsFeature
import Testing

@MainActor
struct MemoryMapTests {
    private let files: SubjectFiles
    private let subject: Subject

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "memory-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func open(_ names: [String]) throws -> DocumentModel {
        let file = try files.createMap("Value", in: subject) { map in
            let middle = map.middle.id
            map.setBoxes(map.boxes + names.map { MapBox(parent: middle, title: $0) })
        }
        let model = DocumentModel(file: file, folder: files.writing(on: file, of: subject), subject: subject.id)
        model.maps = SubjectMaps(files: files, subject: subject)
        return model
    }

    private func draw(_ names: [String], on memory: MemoryMap) {
        memory.mine.map?.change { map in
            let middle = map.middle.id
            map.setBoxes(map.boxes + names.map { MapBox(parent: middle, title: $0) })
        }
    }

    @Test func itStartsWithTheTopicAndGoesOnLater() throws {
        let model = try open(["Bias", "Variance"])
        let memory = try #require(try MemoryMap(of: model))
        #expect(memory.mine.map?.map.boxes.map(\.title) == ["Value"])
        #expect(memory.isEmpty)
        draw(["Bias"], on: memory)
        memory.close()
        let later = try #require(try MemoryMap(of: model))
        #expect(later.mine.map?.map.boxes.count == 2)
        later.startAgain()
        #expect(later.mine.map?.map.boxes.count == 1)
    }

    @Test func whatIsMissingStandsOut() async throws {
        let model = try open(["Bias", "Variance", "Baseline"])
        let memory = try #require(try MemoryMap(of: model))
        draw(["baselines", "Bias"], on: memory)
        await memory.compare()
        let comparison = try #require(memory.comparison)
        #expect(comparison.asked.count == 3)
        #expect(comparison.missing.compactMap { memory.box($0)?.title } == ["Variance"])
        #expect(memory.real?.map?.found?.count == 2)
        memory.toggle(comparison.missing[0])
        #expect(memory.comparison?.missing.isEmpty == true)
        #expect(memory.real?.map?.found == nil)
        // The real one is as it was.
        #expect(model.map?.map.boxes.count == 4)
    }

    @Test func itIsKeptOnlyWhenSomeoneWantsIt() async throws {
        let model = try open(["Bias", "Variance"])
        let memory = try #require(try MemoryMap(of: model))
        draw(["Bias"], on: memory)
        await memory.compare()
        #expect(memory.canBeKept)
        memory.keep()
        #expect(memory.isKept)
        #expect(files.contents(of: subject).notebooks.count == 2)
        memory.throwAway()
        memory.mine.changeIndex { $0.lastPage = 0 }
        memory.mine.save()
        #expect(!FileManager.default.fileExists(atPath: memory.mine.folder.url.path))
        memory.close()
    }
}
