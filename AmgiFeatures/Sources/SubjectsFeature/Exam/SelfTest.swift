//
//  SelfTest.swift
//  SubjectsFeature
//

import AppShared
import Foundation
import Theme

/// Something of a folder that can ask its owner: a map with closed boxes, the
/// covered places of a file, or a side page to write again from memory.
struct SelfTest: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case map(boxes: Int)
        case covers(Int, page: Int)
        case derivation(Derivation)
        /// On a map, where it has no page.
        case boxDerivation(UUID, title: String)
    }

    let file: SubjectFile
    let kind: Kind
    /// "3a" for an own page in a PDF.
    var page: String?

    var id: String {
        switch kind {
        case .map: "\(file.id).map"
        case .covers: "\(file.id).covers"
        case .derivation(let derivation): "\(file.id).\(derivation.id)"
        case .boxDerivation(let id, _): "\(file.id).\(id)"
        }
    }

    var title: String {
        switch kind {
        case .map, .covers: file.name
        case .derivation(let derivation): derivation.title.isEmpty ? SidePageKind.of(derivation.kind).name : derivation.title
        case .boxDerivation(_, let title): title.isEmpty ? L("Side Page") : title
        }
    }

    var detail: String {
        switch kind {
        case .map(let boxes): L("Map, \(L("\(boxes) boxes"))")
        case .covers(let count, _): L("\(count) covered places")
        case .derivation(let derivation): L("Side page, “\(file.name)”, page \(page ?? "\(derivation.page + 1)")")
        case .boxDerivation: L("Side page, “\(file.name)”")
        }
    }

    var symbol: String {
        switch kind {
        case .map: NotebookKind.map.symbol
        case .covers: "rectangle.dashed"
        case .derivation, .boxDerivation: "scroll"
        }
    }

    /// All of one file, the largest first.
    /// - Parameter isWritten: whether there are steps to compare with.
    static func all(in file: SubjectFile, _ index: WritingIndex, isWritten: (UUID) -> Bool) -> [SelfTest] {
        var kinds: [Kind] = []
        // One with only names can still be drawn from memory.
        let boxes = max(MapTest(of: index.map).asked.count, index.map.map { MapComparison.asked(on: $0).count } ?? 0)
        // A map with one box asks nothing.
        if boxes > 1 { kinds.append(.map(boxes: boxes)) }
        if index.map == nil, let first = index.covers.map(\.page).min() { kinds.append(.covers(index.covers.count, page: first)) }
        kinds += index.derivations.filter { isWritten($0.id) }.map(Kind.derivation)
        kinds += (index.map?.derivations ?? []).filter { isWritten($0.derivation.id) }.map {
            .boxDerivation($0.derivation.id, title: $0.derivation.title.isEmpty && !$0.box.title.isEmpty ? $0.box.title : $0.derivation.shownTitle)
        }
        return kinds.map { kind in
            var test = SelfTest(file: file, kind: kind)
            if case .derivation(let derivation) = kind { test.page = index.name(of: derivation.page) }
            return test
        }
    }
}

extension DocumentModel {
    /// Opens with everything hidden, at the right place.
    func start(_ test: SelfTest) {
        switch test.kind {
        case .map: setMode(.test)
        case .covers(_, let page):
            show(page: page)
            setMode(.test)
        case .derivation(let derivation):
            testedDerivation = derivation.id
            open(derivation)
        case .boxDerivation(let id, _):
            testedDerivation = id
            map?.openDerivation(id, on: self)
        }
    }
}
