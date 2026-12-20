import XCTest
@testable import PromptFlowStudio

@MainActor final class LibraryModelTests: XCTestCase {
    func testFolderFilter() throws {
        let container = try StudioPersistence.inMemory(), context = container.mainContext
        let folder = StudioFolder(name: "YouTube"), filed = StudioProject(title: "Filed"), loose = StudioProject(title: "Loose")
        context.insert(folder); context.insert(filed); context.insert(loose); filed.folder = folder
        let model = LibraryModel(); model.folderID = folder.id
        XCTAssertEqual(model.filtered([filed, loose]).map(\.title), ["Filed"])
        model.folderID = nil
        XCTAssertEqual(model.filtered([filed, loose]).count, 2)
    }

    func testSearchSortFavoritesAndTrash() {
        let alpha = StudioProject(title: "Alpha", modifiedAt: Date(timeIntervalSince1970: 1), isFavorite: true, scripts: [StudioScript(body: "welcome keynote")])
        let beta = StudioProject(title: "Beta", modifiedAt: Date(timeIntervalSince1970: 2), scripts: [StudioScript(body: "status")])
        let trash = StudioProject(title: "Old", isTrashed: true)
        let model = LibraryModel(); model.query = "keynote"
        XCTAssertEqual(model.filtered([alpha, beta, trash]).map(\.title), ["Alpha"])
        model.query = ""; model.sort = .modified
        XCTAssertEqual(model.filtered([alpha, beta, trash]).map(\.title), ["Beta", "Alpha"])
        XCTAssertEqual(model.filtered([alpha, beta], favoritesOnly: true).map(\.title), ["Alpha"])
        XCTAssertEqual(model.filtered([trash], includeTrash: true).map(\.title), ["Old"])
    }
}
