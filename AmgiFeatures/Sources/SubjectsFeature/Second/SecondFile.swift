//
//  SecondFile.swift
//  SubjectsFeature
//

import Foundation
import Handwriting

/// How a document gets another file of its folder.
struct SecondFileSource {
    let contents: () -> SubjectContents
    /// Opens it with the same pens.
    let open: (SubjectFile, WritingTools) throws -> DocumentModel
}

// A second file lies beside the first, such as the slides beside a worksheet.
// It has the pens of the first, and the bar writes where someone was last.
extension DocumentModel {
    /// Two files are on the screen.
    var hasCompany: Bool { host != nil || second != nil }

    /// Gets what the bar of the pens puts on a page.
    var front: DocumentModel { secondIsInFront ? second ?? self : self }

    /// The bar of the pens, for one file or for both. Never beside the bar of
    /// a map or the keyboard.
    var showsPens: Bool {
        guard let second else { return hasPens }
        return !needsLowerEdge && !second.needsLowerEdge && (hasPens || second.hasPens)
    }

    /// Someone writes, taps or scrolls here.
    func comesToFront() {
        let root = host ?? self, isSecond = host != nil
        guard root.second != nil, root.secondIsInFront != isSecond else { return }
        root.setSecondInFront(isSecond)
    }

    /// This one and those it goes back to.
    var waiting: [DocumentModel] { Array(sequence(first: self) { $0.origin }) }

    /// Everything that is open. No file may be open twice: each of the two
    /// would save over the other.
    var openDocuments: [DocumentModel] {
        let root = host ?? self
        return root.waiting + (root.second?.waiting ?? [])
    }

    /// The document that a piece is from, at that place.
    func document(of source: PageItem.Source) throws -> DocumentModel? {
        try openSource?(source, openDocuments, host == nil ? nil : tools)
    }

    /// A link led to a document that is in the second file's place already, or
    /// waits below it.
    /// - Returns: whether it is on the screen now.
    func showsAsSecond(_ new: DocumentModel) -> Bool {
        guard let second, second.waiting.contains(where: { $0 === new }) else { return false }
        show(second: new)
        return true
    }

    /// Needs the lower edge, where the pens are.
    private var needsLowerEdge: Bool { typing != nil || asked?.isTyping == true || hasMapBar || map?.naming != nil || isListed }

    /// A map as a list or a wall, with its own bar.
    private var isListed: Bool { map.map { $0.style != .map } == true && mode != .test && openDerivation == nil }

    // MARK: Open and close

    var canHaveSecond: Bool { seconds != nil && !isLocked }

    /// The files that can lie beside this one.
    func secondFiles() -> SubjectContents {
        guard var contents = seconds?.contents() else { return SubjectContents() }
        let open = Set(waiting.map(\.file.id))
        contents.documents.removeAll { open.contains($0.id) }
        contents.notebooks.removeAll { open.contains($0.id) }
        contents.oldVersions = []
        return contents
    }

    /// What fits this one: the solution of a sheet, the sheet of a solution,
    /// and what lay here the last time.
    func fitting(in contents: SubjectContents) -> [SubjectFile] {
        guard second == nil else { return [] }
        let sheets = ExamSheets(contents.documents + [file])
        let partner = sheets.solution(for: file) ?? contents.documents.first { sheets.solution(for: $0)?.id == file.id }
        let last = contents.all.first { $0.id == index.second && $0.id != partner?.id }
        return [partner, last].compactMap(\.self)
    }

    func openSecond(_ file: SubjectFile) throws {
        guard let seconds, file.id != second?.file.id else { return }
        save()
        closeSecond()
        show(second: try seconds.open(file, tools))
        changeIndex { $0.second = file.id }
    }

    /// Shows a document there. A link of the second file goes on beside the
    /// first, and its header goes back.
    func show(second new: DocumentModel) {
        if let old = second, old !== new {
            keepLoop(of: old)
            old.asked = nil
            old.save()
            if !old.waiting.contains(where: { $0 === new }) { new.origin = old }
        }
        set(second: new)
        joinLoop(new)
    }

    /// - Parameter isLeaving: the first file goes away too, and with it comes
    ///   back.
    func closeSecond(isLeaving: Bool = false) {
        guard let second else { return }
        keepLoop(of: second)
        for open in second.waiting {
            open.asked = nil
            open.map?.endNaming()
            open.save()
            open.onClosed?()
        }
        // A new notebook can have got its name just now.
        let id = second.waiting.last?.file.id
        if index.second != id {
            changeIndex { $0.second = id }
            save()
        }
        leftSecond = isLeaving ? id : nil
        set(second: nil)
    }

    /// After a round of cards, or back from a link.
    func bringSecondBack() {
        guard let id = leftSecond, second == nil else { return }
        leftSecond = nil
        guard let file = secondFiles().all.first(where: { $0.id == id }) else { return }
        try? openSecond(file)
    }
}
