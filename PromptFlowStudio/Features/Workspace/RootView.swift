import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding = false
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        ZStack {
            Group {
                #if os(iOS)
                if sizeClass == .compact { CompactWorkspace() } else { RegularWorkspace() }
                #else
                RegularWorkspace()
                #endif
            }
            if !didCompleteOnboarding {
                OnboardingView { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { didCompleteOnboarding = true } }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .preferredColorScheme(preferredColorScheme)
    }

    private var preferredColorScheme: ColorScheme? { appearance == "dark" ? .dark : (appearance == "light" ? .light : nil) }
}

private struct RegularWorkspace: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        @Bindable var router = environment.router
        NavigationSplitView {
            StudioSidebar(destination: $router.destination)
                .navigationSplitViewColumnWidth(min: 220, ideal: StudioTheme.sidebarWidth, max: 300)
        } detail: {
            ZStack(alignment: .topTrailing) {
                DestinationView(destination: router.destination)
                    .id(router.destination)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985)))
                #if os(iOS)
                if router.isInspectorPresented { FloatingInspector().padding(18).transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                #endif
            }.animation(reduceMotion ? nil : .smooth(duration: 0.28), value: router.destination)
        }
        #if os(macOS)
        .inspector(isPresented: $router.isInspectorPresented) { InspectorView().inspectorColumnWidth(min: 240, ideal: 286, max: 380) }
        #endif
        .toolbar { Button { withAnimation(reduceMotion ? nil : .smooth) { router.isInspectorPresented.toggle() } } label: { Label("Inspector", systemImage: "sidebar.right") }.help("Show or hide the inspector") }
    }
}

private struct StudioSidebar: View {
    @Binding var destination: StudioDestination
    var body: some View {
        List {
            Section("Workspace") { rows([.library, .recent, .favorites, .projects]) }
            Section("Create") { rows([.editor, .prompter, .captions, .stage]) }
            Section("Manage") { rows([.presets, .trash, .settings]) }
        }
        .listStyle(.sidebar)
        .navigationTitle("PromptFlow")
        .safeAreaInset(edge: .bottom) { HStack(spacing: 10) { Image(systemName: "waveform.path.ecg.rectangle").foregroundStyle(.tint); VStack(alignment: .leading, spacing: 1) { Text("Studio").font(StudioType.cardTitle); Text("Ready to create").font(.caption).foregroundStyle(.secondary) }; Spacer() }.padding(14).background(StudioTheme.panel) }
    }
    @ViewBuilder private func rows(_ items: [StudioDestination]) -> some View {
        ForEach(items) { item in
            Button { destination = item } label: { HStack(spacing: 11) { Image(systemName: item.icon).frame(width: 22); Text(item.rawValue); Spacer(); if destination == item { Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(.tint) } }.frame(minHeight: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).font(.body.weight(destination == item ? .semibold : .regular))
                .listRowBackground(destination == item ? StudioTheme.selection : Color.clear)
                .accessibilityAddTraits(destination == item ? .isSelected : [])
        }
    }
}

private struct CompactWorkspace: View {
    @Environment(AppEnvironment.self) private var environment
    var body: some View {
        @Bindable var router = environment.router
        TabView(selection: $router.destination) {
            NavigationStack { LibraryView(mode: .library) }.tabItem { Label("Library", systemImage: "rectangle.grid.2x2") }.tag(StudioDestination.library)
            NavigationStack { EditorView() }.tabItem { Label("Editor", systemImage: "square.and.pencil") }.tag(StudioDestination.editor)
            TeleprompterView().tabItem { Label("Prompter", systemImage: "text.viewfinder") }.tag(StudioDestination.prompter)
            NavigationStack { CaptionWorkspaceView() }.tabItem { Label("Captions", systemImage: "captions.bubble") }.tag(StudioDestination.captions)
            NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "gear") }.tag(StudioDestination.settings)
        }
    }
}

struct DestinationView: View {
    let destination: StudioDestination
    var body: some View {
        switch destination {
        case .library, .recent, .favorites, .projects, .trash: LibraryView(mode: destination)
        case .editor: EditorView()
        case .prompter: TeleprompterView()
        case .captions: CaptionWorkspaceView()
        case .presets: PresetsView()
        case .stage: StageView()
        case .settings: SettingsView()
        }
    }
}

private struct InspectorView: View {
    @Environment(AppEnvironment.self) private var environment
    var body: some View { ScrollView { StudioInspectorSection(title: "Workspace") { Text(environment.router.destination.rawValue); Text("Select a project or script to inspect its details.").foregroundStyle(.secondary) }.padding() } }
}

private struct FloatingInspector: View {
    @Environment(AppEnvironment.self) private var environment
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("Inspector").font(StudioType.sectionTitle); Spacer(); StudioIconButton(systemImage: "xmark", label: "Close inspector") { environment.router.isInspectorPresented = false } }
            Divider()
            StudioInspectorSection(title: "Workspace") { Label(environment.router.destination.rawValue, systemImage: environment.router.destination.icon); Text("Contextual controls and details appear here as you work.").font(.callout).foregroundStyle(.secondary) }
        }.padding(18).frame(width: 300).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 20).stroke(StudioTheme.separator)).shadow(color: StudioTheme.shadow, radius: 24, y: 10)
    }
}
