import SwiftData
import SwiftUI

@main struct PromptFlowStudioApp: App {
    @State private var environment = AppEnvironment()
    private let container: ModelContainer

    init() {
        #if DEBUG
        if ScreenshotSamples.isRequested { do { container = try ScreenshotSamples.container(); return } catch { NSLog("Screenshot samples failed: %@", "\(error)") } }
        #endif
        do { container = try StudioPersistence.production() }
        catch { preconditionFailure("Unable to open the document library: \(error.localizedDescription)") }
    }

    var body: some Scene {
        mainWindow
        #if os(macOS)
        Settings { SettingsView().environment(environment).modelContainer(container) }
        #endif
    }

    @SceneBuilder private var mainWindow: some Scene {
        WindowGroup {
            #if DEBUG
            RootView().environment(environment).modifier(ScreenshotTakeReview())
            #else
            RootView().environment(environment)
            #endif
        }
            .modelContainer(container)
            .commands { StudioCommands(environment: environment) }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unifiedCompact)
        #endif
    }
}

struct StudioCommands: Commands {
    let environment: AppEnvironment
    var body: some Commands {
        CommandGroup(replacing: .newItem) { Button("New Project") { NotificationCenter.default.post(name: .newProject, object: nil) }.keyboardShortcut("n") }
        CommandGroup(replacing: .saveItem) { Button("Save") { NotificationCenter.default.post(name: .saveProject, object: nil) }.keyboardShortcut("s") }
        CommandGroup(after: .saveItem) {
            Button("Find") { environment.router.findRequested.toggle() }.keyboardShortcut("f")
            Button("Start Prompter") { environment.router.destination = .prompter }.keyboardShortcut(.return, modifiers: .command)
            Divider()
            Button("Library") { environment.router.destination = .library }.keyboardShortcut("1")
            Button("Editor") { environment.router.destination = .editor }.keyboardShortcut("2")
            Button("Prompter") { environment.router.destination = .prompter }.keyboardShortcut("3")
            Button("Captions") { environment.router.destination = .captions }.keyboardShortcut("4")
            Button("Settings") { environment.router.destination = .settings }.keyboardShortcut(",")
        }
        CommandMenu("Prompter") {
            Button("Play or Pause") { environment.teleprompter.toggle() }.keyboardShortcut(.space, modifiers: [])
            Button("Exit Prompter") { environment.teleprompter.pause(); environment.router.destination = .editor }.keyboardShortcut(.escape, modifiers: [])
        }
    }
}

extension Notification.Name {
    static let newProject = Notification.Name("PromptFlowStudio.newProject")
    static let saveProject = Notification.Name("PromptFlowStudio.saveProject")
}
