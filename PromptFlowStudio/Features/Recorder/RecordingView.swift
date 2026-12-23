import AVFoundation
import AVKit
import SwiftData
import SwiftUI

/// Records with the front camera, or the microphone alone, while the script scrolls at the top of the screen, close to the lens.
struct RecordingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage("defaultSpeed") private var speed = 42.0
    @AppStorage("recordingFontSize") private var fontSize = 30.0
    @AppStorage("recordingScriptBackground") private var scriptBackground = 0.5
    @AppStorage("countdownSeconds") private var countdownSeconds = 3
    /// A background picked here is for this recording only; the next recording starts plain.
    @State private var showsBackground = false
    @State private var greenScreenBackground = ""
    /// Where you sit in front of the background: smaller, standing on the bottom edge. Adjust it afterwards on the Captions screen.
    private let personScale = 0.6
    @State private var backdropRestart = 0
    @State private var model: RecordingViewModel
    /// Separate from the full-screen prompter's engine, so the view underneath cannot also advance it.
    @State private var engine = TeleprompterEngine()
    @State private var recordsAfterCountdown = false
    @State private var saveError: String?
    let script: String

    init(projectID: UUID, scriptID: UUID, scriptSnapshot: String, tracker: PrompterPlaybackTracker, mode: RecordingMode = .camera) {
        _model = State(initialValue: RecordingViewModel(projectID: projectID, scriptID: scriptID, scriptSnapshot: scriptSnapshot, tracker: tracker, mode: mode))
        script = scriptSnapshot
    }

    var body: some View {
        Group {
            if let session = model.completedSession, let url = session.videoURL {
                if model.mode == .voice { RecordedTakeView(url: url, isVoice: true, done: { dismiss() }, editCaptions: { environment.router.destination = .captions; dismiss() }) }
                else { TakeReviewView(session: session, url: url, done: { dismiss() }, editCaptions: { environment.router.destination = .captions; dismiss() }) }
            } else { recorder }
        }
        .onChange(of: model.completedSession?.id, initial: true) { if let session = model.completedSession { store(session) } }
        .alert("The take could not be saved", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) { Button("OK", role: .cancel) {} } message: { Text("\(saveError ?? "") Use Save to Photos to keep a copy of this video.") }
        .environment(\.colorScheme, .dark)
        #if os(macOS)
        .frame(minWidth: 640, idealWidth: 760, minHeight: 560, idealHeight: 640)
        #endif
    }

    /// Stores the take as soon as it exists, so leaving the review screen can never lose it.
    private func store(_ session: RecordingSession) {
        // A take recorded with a background opens on the Captions screen with it; any other take opens plain.
        if let backdrop { session.videoEffects = VideoEffects(greenScreen: true, background: backdrop, personScale: personScale) }
        // Captions are there straight away, made from the script and timed to your voice.
        if session.captionTrack == nil, let track = TakeCaptionMaker.captions(for: session) { session.captionTrack = track; session.captionSource = track.source }
        context.insert(session)
        do { try context.save() } catch { saveError = error.localizedDescription }
        environment.router.selectedRecordingSessionID = session.id
    }

    private var recorder: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                ScriptOverlay(script: script, fontSize: fontSize, backgroundOpacity: scriptBackground, engine: engine, follower: model.follower) { model.tracker.record(.manualScroll, position: scriptPosition, speed: engine.speed) }
                    .frame(maxWidth: 560)
                    .frame(height: geometry.size.height * (verticalSizeClass == .compact ? 0.5 : (model.mode == .voice ? 0.55 : 0.4)))
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
                if let voice = model.voice { VoiceLevelMeter(level: voice.level, isRecording: isRecording); Spacer(minLength: 0) }
                controls
            }.frame(maxWidth: .infinity)
        }
        .background {
            if let camera = model.camera {
                if let backdrop { backdropScene(camera: camera, background: backdrop) }
                else { CameraPreview(recorder: camera).background(.black).ignoresSafeArea() }
            }
            else { LinearGradient(colors: [Color(white: 0.1), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
        }
        .overlay { if case let .countingDown(value) = engine.state { Text("\(value)").font(.system(size: 110, weight: .bold)).foregroundStyle(.white).shadow(radius: 8).accessibilityLabel("Starting in \(value)") } }
        .task { engine.speed = speed; setIdleTimerDisabled(true); await model.prepare() }
        .onChange(of: speed) { _, value in engine.speed = value; if model.tracker.isTracking { model.tracker.record(.scrollSpeedChanged, position: scriptPosition, speed: value) } }
        .onChange(of: engine.offset) { model.tracker.recordPosition(scriptPosition) }
        .onChange(of: engine.state) { _, state in stateChanged(to: state) }
        .onDisappear { engine.stop(); model.recorder.stopSession(); setIdleTimerDisabled(false) }
        .interactiveDismissDisabled(isRecording)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text(statusText).font(.callout).multilineTextAlignment(.center)
            if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(StudioTheme.warning) }
            HStack { Image(systemName: "hare").accessibilityHidden(true); Slider(value: $speed, in: 10...120).accessibilityLabel("Scroll speed"); Image(systemName: "textformat.size").accessibilityHidden(true); Slider(value: $fontSize, in: 20...60).accessibilityLabel("Text size") }
            HStack { Image(systemName: "square.on.square.dashed").accessibilityHidden(true); Slider(value: $scriptBackground, in: 0...1).accessibilityLabel("Script background").accessibilityValue("\(Int((scriptBackground * 100).rounded())) percent dark"); Image(systemName: "square.fill").accessibilityHidden(true) }
            if model.camera != nil { RecordingBackdropPicker(background: $greenScreenBackground, showsBackground: $showsBackground).disabled(isRecording || recordsAfterCountdown) }
            HStack {
                StudioIconButton(systemImage: "xmark", label: "Close recorder") { dismiss() }.disabled(isRecording).keyboardShortcut(.cancelAction)
                Spacer()
                StudioIconButton(systemImage: "backward.end.fill", label: "Restart script") { engine.restart(); if isRecording { engine.start() } }
                Spacer()
                Button(action: toggleRecording) {
                    Image(systemName: isRecording || recordsAfterCountdown ? "stop.fill" : "circle.fill").font(.system(size: 28)).foregroundStyle(.red).frame(width: 68, height: 68).background(.white, in: Circle())
                }.buttonStyle(.plain).disabled(!canToggleRecording).opacity(canToggleRecording ? 1 : 0.4).accessibilityLabel(isRecording ? "Stop recording" : (recordsAfterCountdown ? "Cancel countdown" : "Start recording"))
                Spacer()
                if let camera = model.camera, camera.canSwitchCamera {
                    StudioIconButton(systemImage: "arrow.triangle.2.circlepath.camera", label: camera.cameraPosition == .front ? "Switch to back camera" : "Switch to front camera") { camera.switchCamera() }
                        .disabled(camera.state != .ready || recordsAfterCountdown)
                } else {
                    Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                }
                Spacer()
                StudioIconButton(systemImage: engine.state == .playing ? "pause.fill" : "play.fill", label: engine.state == .playing ? "Pause script" : "Scroll script") { engine.toggle() }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12).frame(maxWidth: 560)
        .foregroundStyle(.white).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(12)
    }

    private var isRecording: Bool { model.recorder.state == .recording || model.recorder.state == .finishing }
    private var canToggleRecording: Bool { model.recorder.state == .recording || model.recorder.state == .ready }

    private func toggleRecording() {
        if isRecording { model.stop(speed: engine.speed, position: scriptPosition); engine.pause(); return }
        if recordsAfterCountdown { engine.cancelCountdown(); return }
        engine.restart(); engine.start(countdown: countdownSeconds)
        if case .countingDown = engine.state { recordsAfterCountdown = true } else { startRecording() }
    }

    private func startRecording() {
        recordsAfterCountdown = false
        // The take will be shown over this background on the Captions screen, with the video starting from the top as it does now.
        if backdrop != nil { backdropRestart += 1 }
        model.start(speed: engine.speed, position: scriptPosition)
    }

    /// The photo or video to show behind you, if one is chosen and switched on.
    private var backdrop: GreenScreenBackground? {
        guard showsBackground, model.camera != nil else { return nil }
        let background = GreenScreenBackgroundStore.decode(greenScreenBackground)
        return background == .green ? nil : background
    }

    /// The background fills the screen and the camera sits in a window where you'll be placed in the finished video.
    private func backdropScene(camera: CameraRecorderService, background: GreenScreenBackground) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = max(0.3, personScale)
            ZStack(alignment: .bottom) {
                RecordingBackdropView(background: background, zoom: 1, restartToken: backdropRestart)
                CameraPreview(recorder: camera)
                    .frame(width: size.width * scale, height: size.height * scale)
                    .clipShape(RoundedRectangle(cornerRadius: scale < 0.98 ? 16 : 0, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(scale < 0.98 ? 0.5 : 0), lineWidth: 1))
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
    }

    private func stateChanged(to state: TeleprompterState) {
        switch state {
        case .playing: if recordsAfterCountdown { startRecording() } else if model.tracker.isTracking { model.tracker.record(.resumed, position: scriptPosition, speed: engine.speed) }
        case .paused: if model.tracker.isTracking { model.tracker.record(.paused, position: scriptPosition, speed: engine.speed) }
        case .idle: recordsAfterCountdown = false
        case .countingDown, .finished: break
        }
    }

    private var statusText: String { switch model.recorder.state { case .idle: model.mode == .voice ? "Preparing microphone…" : "Preparing camera…"; case .requestingPermission: model.mode == .voice ? "Waiting for microphone access…" : "Waiting for camera and microphone access…"; case .ready: model.mode == .voice ? (recordsAfterCountdown ? "Recording starts after the countdown." : "Ready. Read from the top in your own voice.") : (recordsAfterCountdown ? "Look at the camera. Recording starts after the countdown." : "Ready. Read from the top and look at the camera."); case .recording: "Recording"; case .finishing: "Finishing recording…"; case let .denied(message), let .failed(message): message } }
    private var scriptPosition: Double { engine.maximumOffset > 0 ? min(1, max(0, engine.offset / engine.maximumOffset)) : 0 }
    private func setIdleTimerDisabled(_ disabled: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #endif
    }
}

/// Shown right after a take: watch it, save it to Photos or share it.
private struct RecordedTakeView: View {
    let url: URL
    var isVoice = false
    let done: () -> Void
    let editCaptions: () -> Void
    @State private var player = AVPlayer()

    var body: some View {
        VStack(spacing: 16) {
            HStack { Text(isVoice ? "Your Recording" : "Your Take").font(StudioType.sectionTitle); Spacer(); Button("Done", action: done).keyboardShortcut(.cancelAction) }
            VideoPlayer(player: player) {
                if isVoice { Image(systemName: "waveform").font(.system(size: 64, weight: .light)).foregroundStyle(.white.opacity(0.6)).allowsHitTesting(false).accessibilityHidden(true) }
            }.clipShape(RoundedRectangle(cornerRadius: StudioTheme.radius))
            // Photos keeps videos only, so a voice recording is shared or saved to Files instead.
            if isVoice { ShareLink(item: url) { Label("Share or Save to Files", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.borderedProminent) }
            else { VideoSaveBar(url: url) }
            Button(action: editCaptions) { Label("Add Captions", systemImage: "captions.bubble").frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.bordered)
        }
        .padding(18).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.ignoresSafeArea())
        .onAppear { player.replaceCurrentItem(with: AVPlayerItem(url: url)) }
        .onDisappear { player.pause() }
    }
}

/// The scrolling script. It is drawn over the preview only and is never part of the recorded video.
private struct ScriptOverlay: View {
    let script: String
    let fontSize: Double
    /// How dark the panel behind the script is: 0 shows the camera clearly through it, 1 is solid black.
    let backgroundOpacity: Double
    let engine: TeleprompterEngine
    let follower: LiveWordFollower
    let onManualScroll: () -> Void
    @State private var dragStart: Double?

    /// Words already said are dimmed and the next word to say is lit, once recording is listening.
    private var highlighted: AttributedString {
        var text = AttributedString(script)
        let count = follower.spokenCount
        guard follower.isListening || count > 0 else { return text }
        for (index, word) in follower.words.enumerated() {
            guard let range = Range(word.range, in: text) else { continue }
            if index < count { text[range].foregroundColor = .white.opacity(0.45) }
            else if index == count && follower.isListening { text[range].foregroundColor = .black; text[range].backgroundColor = .yellow }
            else { break }
        }
        return text
    }

    var body: some View {
        TimelineView(.animation(paused: engine.state != .playing)) { timeline in
            Color.clear.overlay(alignment: .top) {
                Text(script.isEmpty ? AttributedString("This script is empty.") : highlighted)
                    .font(.system(size: fontSize, weight: .semibold)).lineSpacing(fontSize * 0.25).multilineTextAlignment(.center).foregroundStyle(.white)
                    // Keeps the words readable over a bright room when the panel is see-through.
                    .shadow(color: .black.opacity(0.9 * (1 - backgroundOpacity)), radius: 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { engine.maximumOffset = max(1, $0) }
                    .padding(.horizontal, 16).padding(.top, 14)
                    .offset(y: -engine.offset)
            }
            .onChange(of: timeline.date) { old, new in engine.advance(by: min(0.1, max(0, new.timeIntervalSince(old)))) }
        }
        .mask { LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        .background(.black.opacity(backgroundOpacity))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 4).onChanged { value in
            let start = dragStart ?? engine.offset; dragStart = start
            engine.manuallyPosition(at: start - value.translation.height)
        }.onEnded { _ in dragStart = nil; onManualScroll() })
    }
}

extension View {
    /// The same, presented for an item such as the recording mode.
    @ViewBuilder func recorderCover<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, content: content)
        #else
        sheet(item: item, content: content)
        #endif
    }
    /// Full screen on iPhone and iPad so the script can sit next to the camera; a sheet on Mac.
    @ViewBuilder func recorderCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}

#if os(iOS)
private struct CameraPreview: UIViewRepresentable {
    let recorder: CameraRecorderService
    func makeUIView(context: Context) -> PreviewView { let view = PreviewView(); recorder.attachPreview(view.layerView); return view }
    func updateUIView(_ uiView: PreviewView, context: Context) {}
    final class PreviewView: UIView { override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }; var layerView: AVCaptureVideoPreviewLayer { layer as? AVCaptureVideoPreviewLayer ?? AVCaptureVideoPreviewLayer() }; override init(frame: CGRect) { super.init(frame: frame); layerView.videoGravity = .resizeAspectFill }; required init?(coder: NSCoder) { nil } }
}
#else
private struct CameraPreview: NSViewRepresentable {
    let recorder: CameraRecorderService
    func makeNSView(context: Context) -> PreviewView { let view = PreviewView(); recorder.attachPreview(view.previewLayer); return view }
    func updateNSView(_ nsView: PreviewView, context: Context) {}
    final class PreviewView: NSView { let previewLayer = AVCaptureVideoPreviewLayer(); override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; previewLayer.videoGravity = .resizeAspectFill; layer = previewLayer }; required init?(coder: NSCoder) { nil } }
}
#endif

/// A microphone that swells with your voice, so you can see the recording hears you.
private struct VoiceLevelMeter: View {
    let level: Double
    let isRecording: Bool
    var body: some View {
        ZStack {
            Circle().fill(.red.opacity(isRecording ? 0.25 : 0.1)).frame(width: 96, height: 96).scaleEffect(1 + level * 0.6).animation(.easeOut(duration: 0.08), value: level)
            Circle().fill(.white.opacity(0.1)).frame(width: 96, height: 96)
            Image(systemName: "mic.fill").font(.system(size: 38)).foregroundStyle(isRecording ? .red : .white)
        }
        .frame(height: 160)
        .accessibilityElement().accessibilityLabel(isRecording ? "Recording your voice" : "Microphone ready")
    }
}
