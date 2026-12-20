import Foundation
import Observation

enum ProjectSort: String, CaseIterable, Identifiable { case modified = "Modified", title = "Title", duration = "Duration"; var id: Self { self } }

@MainActor @Observable final class LibraryModel {
    var query = ""
    var sort: ProjectSort = .modified
    var showFavoritesOnly = false
    var folderID: UUID?

    func filtered(_ projects: [StudioProject], includeTrash: Bool = false, favoritesOnly: Bool? = nil) -> [StudioProject] {
        let favorites = favoritesOnly ?? showFavoritesOnly
        return projects.filter { project in
            project.isTrashed == includeTrash && (!favorites || project.isFavorite) && (folderID == nil || project.folder?.id == folderID) &&
            (query.isEmpty || project.title.localizedCaseInsensitiveContains(query) || project.combinedText.localizedCaseInsensitiveContains(query))
        }.sorted { lhs, rhs in
            switch sort {
            case .modified: lhs.modifiedAt > rhs.modifiedAt
            case .title: lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            case .duration: lhs.estimatedDuration > rhs.estimatedDuration
            }
        }
    }
}
