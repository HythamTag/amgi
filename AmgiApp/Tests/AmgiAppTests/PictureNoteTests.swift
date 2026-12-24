import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Testing
@testable import BrowseFeature

@MainActor
@Suite("Picture notes")
struct PictureNoteTests {
    nonisolated private static let mask = "{{c1::image-occlusion:rect:left=.1:top=.2:width=.3:height=.4}}"

    /// A visit to another tab loads the page once more.
    @Test func changesStayWhenThePageComesBackAndAreSavedOnce() async throws {
        let written = LockIsolated<[String]>([])
        let model = withDependencies {
            $0.imageOcclusionClient.getNote = { _ in
                ImageOcclusionNoteData(
                    imageData: Data(), imageName: "a.png", occlusions: Self.mask, header: "Arm", backExtra: "", tags: ["kit"]
                )
            }
            $0.imageOcclusionClient.updateNote = { _, _, header, _, _ in written.withValue { $0.append(header) } }
        } operation: {
            EditImageOcclusionModel(noteId: NoteID(1))
        }
        await model.loadNote()
        #expect(model.masks.count == 1)
        #expect(!model.hasUnsavedChanges && !model.canSave)

        model.header = "Robot arm"
        await model.loadNote()
        #expect(model.header == "Robot arm")
        #expect(model.canSave)

        #expect(await model.save())
        #expect(!model.hasUnsavedChanges)
        #expect(await model.save())
        #expect(written.value == ["Robot arm"])

        // Without a mask there is no card to save.
        model.masks = []
        #expect(!model.canSave)
        #expect(await model.save() == false)
    }
}
