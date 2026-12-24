import AVFoundation
import SwiftData
import SwiftUI

struct PresetsView: View {
    @Environment(\.modelContext) private var context
    @Query private var presets: [TeleprompterPreset]
    var body: some View { Group { if presets.isEmpty { StudioEmptyState(title: "No Presets", message: "Save speed and text settings for repeatable prompting.", systemImage: "slider.horizontal.3") } else { List(presets) { preset in VStack(alignment: .leading) { Text(preset.name).font(.headline); Text("Speed \(Int(preset.speed)) · Text \(Int(preset.fontSize)) pt").foregroundStyle(.secondary) } } } }.navigationTitle("Presets").toolbar { Button { context.insert(TeleprompterPreset()); try? context.save() } label: { Label("New Preset", systemImage: "plus") } } }
}

struct StageView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query private var projects: [StudioProject]
    @State private var showingRecorder = false
    private var project: StudioProject? { projects.first { $0.id == environment.router.selectedProjectID } ?? projects.first { !$0.isTrashed } }
    private var script: StudioScript? { project?.selectedScript }
    var body: some View { VStack(spacing: 20) { Image(systemName: "video.fill").font(.system(size: 64)).foregroundStyle(.secondary); Text("Stage Recording").font(.largeTitle.bold()); Text(script == nil ? "Choose a project with a script before recording." : "Record a camera take linked to \(script?.title ?? "the selected script").").foregroundStyle(.secondary); Button("Record Linked Take") { showingRecorder = true }.buttonStyle(.borderedProminent).disabled(project == nil || script == nil) }.padding().navigationTitle("Stage").recorderCover(isPresented: $showingRecorder) { if let project, let script { RecordingView(projectID: project.id, scriptID: script.id, scriptSnapshot: script.body, tracker: environment.prompterPlaybackTracker) } } }
}

struct SettingsView: View {
    static let privacyPolicy = URL(string: "https://github.com/artizsina/PromptFlow/blob/main/PRIVACY.md")!
    @Environment(AppEnvironment.self) private var environment
    @State private var showingPremium = false
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("defaultSpeed") private var speed = 42.0
    @AppStorage("defaultFontSize") private var fontSize = 48.0
    @AppStorage("countdownSeconds") private var countdownSeconds = 3
    @AppStorage("horizontalMargins") private var horizontalMargins = 24.0
    @AppStorage("showGuideLine") private var showGuideLine = true
    @AppStorage("mirrorMode") private var mirrorMode = false
    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding = false
    var body: some View { Form { 
        #if PREMIUM
        Section("Premium") { Button { showingPremium = true } label: { LabeledContent("SelfiePrompt Premium") { Text(environment.premium.isPremium ? "On" : "Remove the watermark").foregroundStyle(.secondary) } } }
        #endif
        Section("Appearance") { Picker("Theme", selection: $appearance) { Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") } }; Section("Prompter Defaults") { LabeledContent("Speed") { Slider(value: $speed, in: 10...120).frame(minWidth: 180) }; LabeledContent("Font Size") { Slider(value: $fontSize, in: 28...96).frame(minWidth: 180) }; LabeledContent("Margins") { Slider(value: $horizontalMargins, in: 0...200).frame(minWidth: 180) }; Stepper("Countdown: \(countdownSeconds)s", value: $countdownSeconds, in: 0...10); Toggle("Guide Line", isOn: $showGuideLine); Toggle("Mirror Mode", isOn: $mirrorMode) }; Section("Capabilities") { CapabilityRow(name: "Speech recognition", available: true); CapabilityRow(name: "Media import and subtitle export", available: true) }; Section("Help") { Button("Show Welcome Again") { didCompleteOnboarding = false }; Link("Privacy Policy", destination: Self.privacyPolicy) } }.formStyle(.grouped).navigationTitle("Settings")
        #if PREMIUM
        .sheet(isPresented: $showingPremium) { PremiumView() }
        #endif
        .preferredColorScheme(appearance == "dark" ? .dark : (appearance == "light" ? .light : nil)) }
}

private struct CapabilityRow: View { let name: String; let available: Bool; var body: some View { HStack { Text(name); Spacer(); StudioStatusBadge(title: available ? "Available" : "Coming Later", color: available ? StudioTheme.success : .secondary) } } }
