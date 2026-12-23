import SwiftData
import SwiftUI

struct EditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    @Query private var projects: [StudioProject]
    @State private var saveTask: Task<Void, Never>?
    @State private var saveState = "Saved"
    /// Which field the keyboard is typing into, so Done can put the keyboard away.
    @FocusState private var typing: Bool

    private var project: StudioProject? { projects.first { $0.id == environment.router.selectedProjectID } ?? projects.first { !$0.isTrashed } }
    private var script: StudioScript? { project?.selectedScript }

    var body: some View {
        Group {
            if let project, let script { editor(project: project, script: script) }
            else { StudioEmptyState(title: "Your editor is ready", message: "Choose a project from the Library or create a new one to start writing.", systemImage: "square.and.pencil", actionTitle: "Open Library") { environment.router.destination = .library } }
        }.navigationTitle("Editor").onChange(of: scenePhase) { _, phase in if phase != .active { flushSave() } }.onReceive(NotificationCenter.default.publisher(for: .saveProject)) { _ in flushSave() }.onDisappear(perform: flushSave)
    }

    @ViewBuilder private func editor(project: StudioProject, script: StudioScript) -> some View {
        VStack(spacing: 0) {
            HStack { TextField("Project title", text: Bindable(project).title).focused($typing).font(StudioType.sectionTitle).textFieldStyle(.plain).onChange(of: project.title) { scheduleSave(project, script) }; Spacer(); StudioStatusBadge(title: saveState, color: saveState == "Saved" ? StudioTheme.success : (saveState == Self.notSaved ? StudioTheme.warning : .secondary)); Text("\(script.wordCount) words · \(Duration.seconds(script.estimatedDuration).formatted(.time(pattern: .minuteSecond)))").font(StudioType.metadata).foregroundStyle(.secondary) }.padding(.horizontal, 22).padding(.vertical, 14)
            Divider()
            TextEditor(text: Bindable(script).body).focused($typing).font(.body).scrollContentBackground(.hidden).padding(.horizontal, 24).frame(maxWidth: 820).frame(maxWidth: .infinity).onChange(of: script.body) { scheduleSave(project, script) }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { typing = false; flushSave(); environment.router.destination = .library } label: { Label("Library", systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                    .accessibilityLabel("Back to Library")
            }
            ToolbarItemGroup { Button { typing = false; environment.router.destination = .prompter } label: { Label("Start Prompter", systemImage: "play.fill") } }
            #if os(iOS)
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false }.fontWeight(.semibold) }
            #endif
        }
    }

    private func scheduleSave(_ project: StudioProject, _ script: StudioScript) {
        saveTask?.cancel(); saveState = "Saving…"; project.modifiedAt = .now; script.modifiedAt = .now
        saveTask = Task { @MainActor in try? await Task.sleep(for: .milliseconds(500)); guard !Task.isCancelled else { return }; save() }
    }
    private func flushSave() { saveTask?.cancel(); if context.hasChanges { save() } }
    private static let notSaved = "Not saved"
    /// Shows "Not saved" when the save fails, rather than claiming it worked.
    private func save() { do { try context.save(); saveState = "Saved" } catch { saveState = Self.notSaved } }
}
