import Foundation
import Observation

enum StudioDestination: String, CaseIterable, Identifiable {
    case library = "Library", recent = "Recent", favorites = "Favorites", projects = "Projects", presets = "Presets", trash = "Trash", editor = "Editor", prompter = "Prompter", captions = "Captions", stage = "Stage", settings = "Settings"
    var id: Self { self }
    var icon: String {
        switch self { case .library: "rectangle.grid.2x2"; case .recent: "clock"; case .favorites: "star"; case .projects: "folder"; case .presets: "slider.horizontal.3"; case .trash: "trash"; case .editor: "square.and.pencil"; case .prompter: "text.viewfinder"; case .captions: "captions.bubble"; case .stage: "video"; case .settings: "gear" }
    }
}

@MainActor @Observable final class AppRouter {
    var destination: StudioDestination = .library { didSet { if oldValue != destination { previousDestination = oldValue } } }
    /// Where Back on a full-screen page such as the caption editor returns to.
    private(set) var previousDestination: StudioDestination = .library
    var selectedProjectID: UUID?
    var selectedRecordingSessionID: UUID?
    var isInspectorPresented = false
    var findRequested = false
}

@MainActor @Observable final class AppEnvironment {
    let router = AppRouter()
    let teleprompter = TeleprompterEngine()
    let prompterPlaybackTracker = PrompterPlaybackTracker()
    let premium = PremiumStore()
}
