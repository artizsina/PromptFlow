import XCTest
@testable import PromptFlowStudio

@MainActor final class LibraryModelTests: XCTestCase {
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
