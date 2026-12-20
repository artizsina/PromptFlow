import AVFoundation
import SwiftUI

struct RecordingView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: RecordingViewModel
    let engine: TeleprompterEngine
    let onFinished: (RecordingSession) -> Void

    init(projectID: UUID, scriptID: UUID, scriptSnapshot: String, tracker: PrompterPlaybackTracker, engine: TeleprompterEngine, onFinished: @escaping (RecordingSession) -> Void) {
        _model = State(initialValue: RecordingViewModel(projectID: projectID, scriptID: scriptID, scriptSnapshot: scriptSnapshot, tracker: tracker)); self.engine = engine; self.onFinished = onFinished
    }

    var body: some View {
        VStack(spacing: 18) {
            CameraPreview(session: model.recorder.captureSession).frame(minWidth: 420, minHeight: 300).background(.black).clipShape(RoundedRectangle(cornerRadius: StudioTheme.radius))
            Text(statusText).foregroundStyle(.secondary)
            if let error = model.errorMessage { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(StudioTheme.warning) }
            HStack { Button("Cancel") { model.recorder.stopSession(); dismiss() }.keyboardShortcut(.cancelAction).disabled(model.recorder.state == .recording || model.recorder.state == .finishing); Spacer(); if model.recorder.state == .recording || model.recorder.state == .finishing { Button("Stop Recording") { model.stop(speed: engine.speed, position: scriptPosition) }.buttonStyle(.borderedProminent).tint(.red).disabled(model.recorder.state == .finishing) } else { Button("Start Recording") { model.start(speed: engine.speed, position: scriptPosition) }.buttonStyle(.borderedProminent).disabled(model.recorder.state != .ready) } }
        }.padding(20).frame(idealWidth: 680, idealHeight: 520).task { await model.prepare() }.onChange(of: model.completedSession?.id) { if let session = model.completedSession { onFinished(session); model.recorder.stopSession(); dismiss() } }
    }
    private var statusText: String { switch model.recorder.state { case .idle: "Preparing camera…"; case .requestingPermission: "Waiting for camera and microphone access…"; case .ready: "Ready to record this prompter take."; case .recording: "Recording video, audio, and prompter timing."; case .finishing: "Finishing recording…"; case let .denied(message), let .failed(message): message } }
    private var scriptPosition: Double { engine.maximumOffset > 0 ? min(1, max(0, engine.offset / engine.maximumOffset)) : 0 }
}

#if os(iOS)
private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView { let view = PreviewView(); view.layerView.session = session; return view }
    func updateUIView(_ uiView: PreviewView, context: Context) { uiView.layerView.session = session }
    final class PreviewView: UIView { override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }; var layerView: AVCaptureVideoPreviewLayer { layer as? AVCaptureVideoPreviewLayer ?? AVCaptureVideoPreviewLayer() }; override init(frame: CGRect) { super.init(frame: frame); layerView.videoGravity = .resizeAspectFill }; required init?(coder: NSCoder) { nil } }
}
#else
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> PreviewView { let view = PreviewView(); view.previewLayer.session = session; return view }
    func updateNSView(_ nsView: PreviewView, context: Context) { nsView.previewLayer.session = session }
    final class PreviewView: NSView { let previewLayer = AVCaptureVideoPreviewLayer(); override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; previewLayer.videoGravity = .resizeAspectFill; layer = previewLayer }; required init?(coder: NSCoder) { nil } }
}
#endif
