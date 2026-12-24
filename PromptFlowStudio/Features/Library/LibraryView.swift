import SwiftData
import SwiftUI

struct LibraryView: View {
    let mode: StudioDestination
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var environment
    @Query(sort: \StudioProject.modifiedAt, order: .reverse) private var projects: [StudioProject]
    @Query(sort: \StudioFolder.name) private var folders: [StudioFolder]
    @State private var model = LibraryModel()
    @State private var grid = true
    @FocusState private var searchFocused: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var projectToDelete: StudioProject?
    @State private var confirmingEmptyTrash = false

    var shownProjects: [StudioProject] {
        model.filtered(projects, includeTrash: mode == .trash, favoritesOnly: mode == .favorites ? true : nil)
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if sizeClass == .compact {
                // iPhone: the search field gets the whole row; New Project and the view options are in the toolbar.
                LibrarySearchField(query: $model.query, searchFocused: $searchFocused)
                    .frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 10).background(StudioTheme.panel)
            } else {
                LibraryCommandBar(query: $model.query, sort: $model.sort, favoritesOnly: $model.showFavoritesOnly, folderID: $model.folderID, folders: folders, grid: $grid, searchFocused: $searchFocused, filterAvailable: mode != .favorites && mode != .trash, newProject: createProject)
            }
            Divider()
            Group {
                if shownProjects.isEmpty { emptyState }
                else if grid { ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 18)], spacing: 18) { ForEach(shownProjects) { project in ProjectCard(project: project, isSelected: environment.router.selectedProjectID == project.id, select: { select(project) }, menu: { projectMenu(project) }) } }.padding(22).frame(maxWidth: StudioTheme.contentWidth) }.frame(maxWidth: .infinity) }
                else { List(shownProjects) { project in ProjectRow(project: project, isSelected: environment.router.selectedProjectID == project.id).contentShape(Rectangle()).onTapGesture { select(project) }.contextMenu { projectMenu(project) }.swipeActions { Button(mode == .trash ? "Restore" : "Trash") { toggleTrash(project) } } }.listStyle(.inset) }
            }
        }
        .background(StudioTheme.canvas)
        .navigationTitle(mode.rawValue)
        .toolbar {
            // iPhone has no sidebar, so Trash is reached from here.
            if sizeClass == .compact && mode == .library {
                ToolbarItem { NavigationLink { LibraryView(mode: .trash) } label: { Label("Trash", systemImage: "trash") } }
                ToolbarItem { compactOptions }
                ToolbarItem { Button(action: createProject) { Label("New Project", systemImage: "plus") }.buttonStyle(.borderedProminent) }
            }
            if mode == .trash && !shownProjects.isEmpty {
                ToolbarItem { Button("Empty Trash", role: .destructive) { confirmingEmptyTrash = true } }
            }
        }
        .confirmationDialog("Delete this project permanently?", isPresented: Binding(get: { projectToDelete != nil }, set: { if !$0 { projectToDelete = nil } }), titleVisibility: .visible) {
            Button("Delete Permanently", role: .destructive) { if let project = projectToDelete { deletePermanently([project]) }; projectToDelete = nil }
        } message: { Text("This can't be undone.") }
        .confirmationDialog("Empty Trash?", isPresented: $confirmingEmptyTrash, titleVisibility: .visible) {
            Button("Delete \(shownProjects.count) \(shownProjects.count == 1 ? "Project" : "Projects")", role: .destructive) { deletePermanently(shownProjects) }
        } message: { Text("Every project in Trash is deleted permanently. This can't be undone.") }
        .onReceive(NotificationCenter.default.publisher(for: .newProject)) { _ in createProject() }
        .onChange(of: environment.router.findRequested) { searchFocused = true }
    }

    /// On iPhone, the sort, folder, favorites and layout choices the wider command bar shows, in one menu.
    private var compactOptions: some View {
        @Bindable var model = model
        return Menu {
            Picker("Sort", selection: $model.sort) { ForEach(ProjectSort.allCases) { Text($0.rawValue).tag($0) } }
            if !folders.isEmpty { Picker("Folder", selection: $model.folderID) { Text("All Folders").tag(UUID?.none); ForEach(folders) { Text($0.name).tag(UUID?.some($0.id)) } } }
            Toggle("Favorites Only", systemImage: "star", isOn: $model.showFavoritesOnly)
            Picker("Layout", selection: $grid) { Label("Grid", systemImage: "square.grid.2x2").tag(true); Label("List", systemImage: "list.bullet").tag(false) }
        } label: { Label("View Options", systemImage: "line.3.horizontal.decrease.circle") }
    }

    @ViewBuilder private var emptyState: some View {
        if model.query.isEmpty && model.folderID == nil && mode != .trash {
            StudioEmptyState(title: emptyTitle, message: emptyMessage, systemImage: "doc.text", actionTitle: "Create Project", action: createProject)
        } else {
            StudioEmptyState(title: emptyTitle, message: emptyMessage, systemImage: mode == .trash ? "trash" : "magnifyingglass")
        }
    }

    private var emptyTitle: String { if mode == .trash { return "Nothing in Trash" }; if !model.query.isEmpty { return "No Matches" }; if model.folderID != nil { return "Nothing in This Folder" }; if mode == .favorites { return "No Favorites Yet" }; return "A clear space for your next story" }
    private var emptyMessage: String { if mode == .trash { return "Projects moved here can be restored when you need them." }; if !model.query.isEmpty { return "Try another title or phrase from your script." }; if model.folderID != nil { return "Choose another folder, or file a project here from its context menu." }; if mode == .favorites { return "Favorite important projects to keep them close." }; return "Create a project, shape your script, and move naturally into prompting." }

    @ViewBuilder private func projectMenu(_ project: StudioProject) -> some View {
        Button(project.isFavorite ? "Remove Favorite" : "Favorite", systemImage: "star") { toggleFavorite(project) }
        if !project.isTrashed {
            Button("Duplicate", systemImage: "plus.square.on.square") { project.duplicate(in: context); try? context.save() }
            Menu("Move to Folder", systemImage: "folder") {
                ForEach(folders) { folder in Button(folder.name) { move(project, to: folder) } }
                ForEach(StudioFolder.suggestedNames.filter { name in !folders.contains { $0.name == name } }, id: \.self) { name in Button(name) { move(project, toNewFolder: name) } }
                if project.folder != nil { Divider(); Button("Remove from Folder") { move(project, to: nil) } }
            }
        }
        Button(project.isTrashed ? "Restore" : "Move to Trash", systemImage: project.isTrashed ? "arrow.uturn.backward" : "trash") { toggleTrash(project) }
        if project.isTrashed { Button("Delete Permanently", systemImage: "trash.slash", role: .destructive) { projectToDelete = project } }
    }

    /// Removes a project and its scripts for good. Its takes stay in Captions, where each can be deleted.
    private func deletePermanently(_ projects: [StudioProject]) { projects.forEach(context.delete); try? context.save() }

    private func move(_ project: StudioProject, to folder: StudioFolder?) { project.folder = folder; project.modifiedAt = .now; try? context.save() }
    private func move(_ project: StudioProject, toNewFolder name: String) { let folder = StudioFolder(name: name); context.insert(folder); move(project, to: folder) }

    private func createProject() {
        let script = StudioScript(title: "Main Script")
        let project = StudioProject(scripts: [script]); project.selectedScriptID = script.id
        context.insert(project)
        project.folder = folders.first { $0.id == model.folderID }
        try? context.save(); select(project)
    }
    private func select(_ project: StudioProject) { environment.router.selectedProjectID = project.id; environment.router.destination = .editor }
    private func toggleFavorite(_ project: StudioProject) { project.isFavorite.toggle(); project.modifiedAt = .now; try? context.save() }
    private func toggleTrash(_ project: StudioProject) { project.isTrashed.toggle(); project.modifiedAt = .now; try? context.save() }
}

private struct LibraryCommandBar: View {
    @Binding var query: String
    @Binding var sort: ProjectSort
    @Binding var favoritesOnly: Bool
    @Binding var folderID: UUID?
    let folders: [StudioFolder]
    @Binding var grid: Bool
    var searchFocused: FocusState<Bool>.Binding
    let filterAvailable: Bool
    let newProject: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            controls
            ScrollView(.horizontal, showsIndicators: false) { controls.frame(minWidth: 760) }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(StudioTheme.panel)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            LibrarySearchField(query: $query, searchFocused: searchFocused).frame(width: 230)
            Divider().frame(height: 22)
            Button(action: newProject) { Label("New Project", systemImage: "plus") }.buttonStyle(.borderedProminent).keyboardShortcut("n", modifiers: .command)
            Spacer(minLength: 8)
            if !folders.isEmpty { Picker("Folder", selection: $folderID) { Text("All Folders").tag(UUID?.none); ForEach(folders) { Text($0.name).tag(UUID?.some($0.id)) } }.labelsHidden().frame(width: 130).accessibilityLabel("Filter by folder") }
            Picker("Sort", selection: $sort) { ForEach(ProjectSort.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden().frame(width: 118).accessibilityLabel("Sort projects")
            Button { favoritesOnly.toggle() } label: { Image(systemName: favoritesOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }.buttonStyle(.bordered).disabled(!filterAvailable).accessibilityLabel("Filter favorites").accessibilityValue(favoritesOnly ? "On" : "Off")
            Picker("Layout", selection: $grid) { Image(systemName: "square.grid.2x2").tag(true); Image(systemName: "list.bullet").tag(false) }.pickerStyle(.segmented).labelsHidden().frame(width: 86).accessibilityLabel("Project layout")
        }.controlSize(.small)
    }
}

private struct LibrarySearchField: View {
    @Binding var query: String
    var searchFocused: FocusState<Bool>.Binding
    var body: some View {
        HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("Search projects", text: $query).textFieldStyle(.plain).focused(searchFocused); if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search") } }
            .padding(.horizontal, 11).frame(minHeight: 36).background(StudioTheme.elevated, in: RoundedRectangle(cornerRadius: StudioTheme.compactRadius, style: .continuous)).overlay(RoundedRectangle(cornerRadius: StudioTheme.compactRadius).stroke(StudioTheme.separator))
    }
}

private struct ProjectCard<MenuItems: View>: View {
    let project: StudioProject; let isSelected: Bool; let select: () -> Void; @ViewBuilder let menu: () -> MenuItems
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(StudioTheme.selection)
                    Image(systemName: thumbnailIcon).font(.system(size: 34, weight: .light)).foregroundStyle(.tint).frame(maxWidth: .infinity, maxHeight: .infinity)
                    Text(project.modifiedAt, format: .dateTime.month(.abbreviated).day()).font(StudioType.metadata).padding(7).background(.regularMaterial, in: Capsule()).padding(10)
                }.frame(height: 104)
                VStack(alignment: .leading, spacing: 7) {
                    HStack { Text(project.title).font(StudioType.cardTitle).lineLimit(1); Spacer(); Image(systemName: project.isFavorite ? "star.fill" : "star").foregroundStyle(project.isFavorite ? .yellow : .secondary) }
                    Text(project.combinedText.isEmpty ? "No script text yet" : project.combinedText).font(.callout).lineLimit(2).foregroundStyle(.secondary).frame(minHeight: 38, alignment: .top)
                    HStack(spacing: 6) { ForEach(tags, id: \.self) { StudioStatusBadge(title: $0, color: .secondary) } }
                    HStack { Label("\(project.wordCount)", systemImage: "text.word.spacing"); Spacer(); Label(Duration.seconds(project.estimatedDuration).formatted(.time(pattern: .minuteSecond)), systemImage: "clock") }.font(StudioType.metadata).foregroundStyle(.secondary)
                }
            }.padding(14).background(StudioTheme.elevated, in: RoundedRectangle(cornerRadius: StudioTheme.radius, style: .continuous)).overlay(RoundedRectangle(cornerRadius: StudioTheme.radius).stroke(isSelected ? Color.accentColor : StudioTheme.separator, lineWidth: isSelected ? 2 : 0.5))
        }
        .buttonStyle(.plain).contentShape(RoundedRectangle(cornerRadius: StudioTheme.radius)).scaleEffect(isHovered && !reduceMotion ? 1.012 : 1).shadow(color: StudioTheme.shadow.opacity(isHovered || isSelected ? 1 : 0.55), radius: isHovered || isSelected ? 18 : 8, y: isHovered || isSelected ? 8 : 3).animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isHovered).onHover { isHovered = $0 }
        .contextMenu { menu() }
        .accessibilityHint("Opens the project editor").accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
    private var thumbnailIcon: String { if project.wordCount == 0 { return "doc" }; if project.selectedScript?.sections.isEmpty == false { return "text.alignleft" }; return project.wordCount > 500 ? "doc.richtext" : "text.page" }
    private var tags: [String] { var values = [project.scripts.count == 1 ? "1 script" : "\(project.scripts.count) scripts"]; let sections = project.selectedScript?.sections.count ?? 0; if sections > 0 { values.append("\(sections) sections") }; if let folder = project.folder { values.insert(folder.name, at: 0) }; if project.isFavorite { values.append("Favorite") }; return Array(values.prefix(2)) }
}

private struct ProjectRow: View {
    let project: StudioProject; let isSelected: Bool
    var body: some View { HStack(spacing: 12) { Image(systemName: project.isFavorite ? "star.fill" : "doc.text").foregroundStyle(project.isFavorite ? .yellow : .accentColor).frame(width: 28, height: 28).background(StudioTheme.selection, in: RoundedRectangle(cornerRadius: 7)); VStack(alignment: .leading, spacing: 3) { Text(project.title).font(StudioType.cardTitle); Text("\(project.wordCount) words · \(project.scripts.count) scripts").font(StudioType.metadata).foregroundStyle(.secondary) }; Spacer(); Text(project.modifiedAt, style: .relative).font(StudioType.metadata).foregroundStyle(.secondary) }.padding(.vertical, 6).frame(minHeight: 50).listRowBackground(isSelected ? StudioTheme.selection : Color.clear).accessibilityAddTraits(isSelected ? .isSelected : []) }
}
