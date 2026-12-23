import SwiftData
import SwiftUI

struct TeleprompterView: View {
    @Environment(AppEnvironment.self) private var environment
    @Query private var projects: [StudioProject]
    @State private var controlsVisible = true
    @AppStorage("defaultFontSize") private var fontSize = 48.0
    @AppStorage("defaultSpeed") private var defaultSpeed = 42.0
    @AppStorage("countdownSeconds") private var countdownSeconds = 3
    @AppStorage("horizontalMargins") private var horizontalMargins = 24.0
    @AppStorage("showGuideLine") private var showGuideLine = true
    @AppStorage("mirrorMode") private var mirrored = false
    /// The kind of take being recorded; set opens the recorder. Passing it as the cover's item keeps the button's choice.
    @State private var recordingMode: RecordingMode?
    @State private var manualStartOffset: Double?

    private var script: StudioScript? { projects.first { $0.id == environment.router.selectedProjectID }?.selectedScript ?? projects.first { !$0.isTrashed }?.selectedScript }
    private var project: StudioProject? { projects.first { $0.id == environment.router.selectedProjectID } ?? projects.first { !$0.isTrashed } }

    var body: some View {
        @Bindable var engine = environment.teleprompter
        ZStack {
            Color.black.ignoresSafeArea()
            if let script, !script.body.isEmpty {
                GeometryReader { geometry in
                    TimelineView(.animation(paused: engine.state != .playing)) { timeline in
                        Text(script.body).font(.system(size: fontSize, weight: .medium)).foregroundStyle(.white).lineSpacing(fontSize * 0.42).frame(maxWidth: min(900, max(120, geometry.size.width - horizontalMargins * 2)), alignment: .leading).fixedSize(horizontal: false, vertical: true).onGeometryChange(for: Double.self) { $0.size.height } action: { engine.maximumOffset = max(1, $0) }.scaleEffect(x: mirrored ? -1 : 1, y: 1).offset(y: geometry.size.height * 0.42 - engine.offset).frame(maxWidth: .infinity, alignment: .top).onChange(of: timeline.date) { old, new in engine.advance(by: min(0.1, max(0, new.timeIntervalSince(old)))) }
                    }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 4).onChanged { value in if manualStartOffset == nil { manualStartOffset = engine.offset }; engine.manuallyPosition(at: (manualStartOffset ?? engine.offset) - value.translation.height) }.onEnded { _ in if environment.prompterPlaybackTracker.isTracking { environment.prompterPlaybackTracker.record(.manualScroll, position: scriptPosition, speed: engine.speed) }; manualStartOffset = nil })
                }
                if showGuideLine { Rectangle().fill(.red.opacity(0.65)).frame(height: 2).allowsHitTesting(false) }
            } else { StudioEmptyState(title: "No Script", message: "Choose a project with script text in the Editor.", systemImage: "text.viewfinder").foregroundStyle(.white) }
            if controlsVisible { controls }
            if case let .countingDown(value) = engine.state { Text("\(value)").font(.system(size: 120, weight: .bold)).foregroundStyle(.white).accessibilityLabel("Starting in \(value)") }
        }
        .contentShape(Rectangle()).onTapGesture { controlsVisible.toggle() }
        .onAppear { engine.speed = defaultSpeed; engine.countdownSeconds = countdownSeconds }
        .onChange(of: defaultSpeed) { _, speed in engine.speed = speed }
        .onChange(of: countdownSeconds) { _, seconds in engine.countdownSeconds = seconds }
        .onDisappear { engine.pause(); setIdleTimerDisabled(false) }
        .onChange(of: engine.state) { _, state in
            setIdleTimerDisabled(state == .playing)
            guard environment.prompterPlaybackTracker.isTracking else { return }
            let position = scriptPosition
            switch state { case .playing: environment.prompterPlaybackTracker.record(.resumed, position: position, speed: engine.speed); case .paused: environment.prompterPlaybackTracker.record(.paused, position: position, speed: engine.speed); case .finished, .idle: break; case .countingDown: break }
        }
        .onChange(of: engine.speed) { _, speed in defaultSpeed = speed; if environment.prompterPlaybackTracker.isTracking { environment.prompterPlaybackTracker.record(.scrollSpeedChanged, position: scriptPosition, speed: speed) } }
        .onChange(of: engine.offset) { _, _ in environment.prompterPlaybackTracker.recordPosition(scriptPosition) }
        .recorderCover(item: $recordingMode) { mode in if let project, let script { RecordingView(projectID: project.id, scriptID: script.id, scriptSnapshot: script.body, tracker: environment.prompterPlaybackTracker, mode: mode) } }
        .accessibilityAction(named: "Play or pause") { engine.toggle() }
    }

    private var controls: some View {
        @Bindable var engine = environment.teleprompter
        return VStack { HStack { StudioStatusBadge(title: stateLabel, color: .white); Spacer(); StudioIconButton(systemImage: "mic.fill", label: "Record voice only") { engine.pause(); recordingMode = .voice }.disabled(script == nil); StudioIconButton(systemImage: "video.fill", label: "Record with front camera") { engine.pause(); recordingMode = .camera }.disabled(script == nil); StudioIconButton(systemImage: mirrored ? "arrow.left.and.right.righttriangle.left.righttriangle.right.fill" : "arrow.left.and.right.righttriangle.left.righttriangle.right", label: "Mirror prompt") { mirrored.toggle() } }.padding(); Spacer(); VStack(spacing: 12) { HStack { Text("Speed"); Slider(value: $engine.speed, in: 10...120); Text("\(Int(engine.speed))") }; HStack { Text("Text"); Slider(value: $fontSize, in: 28...96); Text("\(Int(fontSize))") }; HStack(spacing: 20) { StudioIconButton(systemImage: "backward.end.fill", label: "Restart") { engine.restart() }; Button { engine.toggle() } label: { Image(systemName: engine.state == .playing ? "pause.fill" : "play.fill").font(.title).frame(width: 64, height: 64).background(.white, in: Circle()).foregroundStyle(.black) }.accessibilityLabel(engine.state == .playing ? "Pause" : "Play"); StudioIconButton(systemImage: "xmark", label: "Exit prompter") { engine.pause(); environment.router.destination = .editor } } }.padding().background { Color.black.ignoresSafeArea(edges: .bottom).overlay(alignment: .top) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 36).offset(y: -36).allowsHitTesting(false) } }.foregroundStyle(.white) }
    }
    private var stateLabel: String { switch environment.teleprompter.state { case .idle: "Ready"; case .countingDown: "Countdown"; case .playing: "Playing"; case .paused: "Paused"; case .finished: "Finished" } }
    private var scriptPosition: Double { let maximum = max(0.001, environment.teleprompter.maximumOffset); return min(1, max(0, environment.teleprompter.offset / maximum)) }
    private func setIdleTimerDisabled(_ disabled: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #endif
    }
}
