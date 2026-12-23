@preconcurrency import AVFoundation
import Foundation
import Observation

enum CameraRecorderState: Equatable { case idle, requestingPermission, ready, recording, finishing, denied(String), failed(String) }

@MainActor @Observable final class CameraRecorderService: NSObject, AVCaptureFileOutputRecordingDelegate {
    private(set) var state: CameraRecorderState = .idle
    let captureSession = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()
    /// The microphone audio while recording, for following the script word by word.
    let audioTap = AudioSampleTap()
    private var completion: ((Result<RecordedTake, Error>) -> Void)?
    private var configured = false
    @ObservationIgnored private var cameraDevice: AVCaptureDevice?
    @ObservationIgnored private var cameraInput: AVCaptureDeviceInput?
    /// The side of the phone the camera faces. Starts on the front camera, which faces the presenter.
    private(set) var cameraPosition: AVCaptureDevice.Position = .front
    @ObservationIgnored private weak var previewLayer: AVCaptureVideoPreviewLayer?
    #if os(iOS)
    @ObservationIgnored private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var rotationObservation: NSKeyValueObservation?
    #endif

    func prepare() async {
        guard !configured else { state = .ready; return }
        state = .requestingPermission
        let camera = await permission(for: .video)
        let microphone = await permission(for: .audio)
        guard camera else { state = .denied("Camera access is required to record a take."); return }
        guard microphone else { state = .denied("Microphone access is required to record spoken audio."); return }
        do {
            // AVFoundation raises an exception if startRunning is called before commitConfiguration, so configure first and start afterwards.
            captureSession.beginConfiguration()
            let failure = try configureInputsAndOutput()
            captureSession.commitConfiguration()
            if let failure { state = .failed(failure); return }
            configured = true; followDeviceRotation(); captureSession.startRunning(); state = .ready
        } catch { captureSession.commitConfiguration(); state = .failed(error.localizedDescription) }
    }

    /// Adds the presenter camera, the microphone and the movie output. Returns a message when the device cannot record.
    private func configureInputsAndOutput() throws -> String? {
        captureSession.sessionPreset = .high
        guard let cameraDevice = Self.camera(facing: cameraPosition), let audioDevice = AVCaptureDevice.default(for: .audio) else { return "A camera or microphone is not available." }
        let cameraInput = try AVCaptureDeviceInput(device: cameraDevice), audioInput = try AVCaptureDeviceInput(device: audioDevice)
        guard captureSession.canAddInput(cameraInput), captureSession.canAddInput(audioInput), captureSession.canAddOutput(movieOutput) else { return "The recording session could not be configured." }
        captureSession.addInput(cameraInput); captureSession.addInput(audioInput); captureSession.addOutput(movieOutput)
        self.cameraDevice = cameraDevice; self.cameraInput = cameraInput
        // Optional: if the device can't share the microphone with a second output, recording still works without word highlighting.
        if captureSession.canAddOutput(audioDataOutput) {
            captureSession.addOutput(audioDataOutput)
            audioDataOutput.setSampleBufferDelegate(audioTap, queue: DispatchQueue(label: "PromptFlow.speechAudio"))
        }
        return nil
    }

    func startRecording(to url: URL, completion: @escaping (Result<RecordedTake, Error>) -> Void) {
        guard state == .ready else { return }
        applyCaptureRotation(); self.completion = completion; state = .recording; movieOutput.startRecording(to: url, recordingDelegate: self)
    }
    func stopRecording() { guard movieOutput.isRecording else { return }; state = .finishing; movieOutput.stopRecording() }
    func attachPreview(_ layer: AVCaptureVideoPreviewLayer) { previewLayer = layer; layer.session = captureSession; followDeviceRotation() }

    /// Macs may report no position, so fall back to the default camera.
    private static func camera(facing position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) ?? AVCaptureDevice.default(for: .video)
    }

    /// True when the device has both a front and a back camera to switch between.
    var canSwitchCamera: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil
            && AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    /// Swaps between the front and back cameras. Not allowed while a take is being recorded.
    func switchCamera() {
        guard state == .ready, let oldInput = cameraInput else { return }
        let position: AVCaptureDevice.Position = cameraPosition == .front ? .back : .front
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: device) else { return }
        captureSession.beginConfiguration()
        captureSession.removeInput(oldInput)
        if captureSession.canAddInput(newInput) {
            captureSession.addInput(newInput)
            cameraInput = newInput; cameraDevice = device; cameraPosition = position
        } else {
            captureSession.addInput(oldInput)
        }
        captureSession.commitConfiguration()
        followDeviceRotation()
    }

    private func followDeviceRotation() {
        #if os(iOS)
        guard let cameraDevice, let previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: cameraDevice, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { @Sendable [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor in self?.rotate(self?.previewLayer?.connection, to: angle) }
        }
        #endif
    }

    private func applyCaptureRotation() {
        #if os(iOS)
        if let rotationCoordinator { rotate(movieOutput.connection(with: .video), to: rotationCoordinator.videoRotationAngleForHorizonLevelCapture) }
        #endif
    }

    #if os(iOS)
    private func rotate(_ connection: AVCaptureConnection?, to angle: CGFloat) {
        if let connection, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }
    #endif

    func stopSession() { if captureSession.isRunning { captureSession.stopRunning() } }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let outcome = Self.outcome(of: error)
        let duration = output.recordedDuration.seconds
        if outcome.failure != nil { try? FileManager.default.removeItem(at: outputFileURL) }
        Task { @MainActor [weak self] in
            guard let self else { return }
            // A failed take must not lock the record button: go back to ready while the camera is still running.
            state = captureSession.isRunning || outcome.failure == nil ? .ready : .failed(outcome.failure ?? "Recording failed.")
            if let failure = outcome.failure { completion?(.failure(CameraRecorderFailure(message: failure))) }
            else { completion?(.success(RecordedTake(url: outputFileURL, duration: duration.isFinite ? duration : 0, note: outcome.note))) }
            completion = nil
        }
    }

    /// iOS can end a take with an error (the app went to the background, storage filled up) and still leave a playable video.
    /// It says so with AVErrorRecordingSuccessfullyFinishedKey; only a take without that flag is lost.
    nonisolated static func outcome(of error: Error?) -> (failure: String?, note: String?) {
        guard let error else { return (nil, nil) }
        let finished = (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false
        return finished ? (nil, "Recording stopped early: \(error.localizedDescription) The video up to that point was kept.") : (error.localizedDescription, nil)
    }

    private func permission(for mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: mediaType)
        case .denied, .restricted: false
        @unknown default: false
        }
    }
}

struct RecordedTake: Sendable { let url: URL; let duration: TimeInterval; let note: String? }

private struct CameraRecorderFailure: Error, LocalizedError { let message: String; var errorDescription: String? { message } }

