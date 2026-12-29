import AppCore
import Testing

@Suite struct NoteMarkTests {
    @Test func onlyWholeTagsMatchIgnoringCase() {
        #expect(NoteMark.isMarked(tags: " vocab  MaRkEd grammar "))
        #expect(!NoteMark.isMarked(tags: "unmarked marked::child parent::marked"))
        #expect(!NoteMark.isMarked(tags: ""))
    }
}
