@preconcurrency import AVFoundation
import Foundation
import Observation

enum CameraRecorderState: Equatable { case idle, requestingPermission, ready, recording, finishing, denied(String), failed(String) }

@MainActor @Observable final class CameraRecorderService: NSObject, AVCaptureFileOutputRecordingDelegate {
    private(set) var state: CameraRecorderState = .idle
    let captureSession = AVCaptureSession()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var completion: ((Result<URL, Error>) -> Void)?
    private var configured = false
    @ObservationIgnored private var cameraDevice: AVCaptureDevice?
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
            captureSession.beginConfiguration(); captureSession.sessionPreset = .high
            defer { captureSession.commitConfiguration() }
            guard let cameraDevice = Self.presenterCamera(), let audioDevice = AVCaptureDevice.default(for: .audio) else { state = .failed("A camera or microphone is not available."); return }
            let cameraInput = try AVCaptureDeviceInput(device: cameraDevice), audioInput = try AVCaptureDeviceInput(device: audioDevice)
            guard captureSession.canAddInput(cameraInput), captureSession.canAddInput(audioInput), captureSession.canAddOutput(movieOutput) else { state = .failed("The recording session could not be configured."); return }
            captureSession.addInput(cameraInput); captureSession.addInput(audioInput); captureSession.addOutput(movieOutput)
            configured = true; self.cameraDevice = cameraDevice; followDeviceRotation(); captureSession.startRunning(); state = .ready
        } catch { state = .failed(error.localizedDescription) }
    }

    func startRecording(to url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        guard state == .ready else { return }
        applyCaptureRotation(); self.completion = completion; state = .recording; movieOutput.startRecording(to: url, recordingDelegate: self)
    }
    func stopRecording() { guard movieOutput.isRecording else { return }; state = .finishing; movieOutput.stopRecording() }
    func attachPreview(_ layer: AVCaptureVideoPreviewLayer) { previewLayer = layer; layer.session = captureSession; followDeviceRotation() }

    /// The front camera faces the presenter while they read. Macs may report no position, so fall back to the default camera.
    private static func presenterCamera() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) ?? AVCaptureDevice.default(for: .video)
    }

    private func followDeviceRotation() {
        #if os(iOS)
        guard let cameraDevice, let previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: cameraDevice, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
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
        let message = error?.localizedDescription
        Task { @MainActor [weak self] in
            guard let self else { return }
            state = message == nil ? .ready : .failed(message ?? "Recording failed.")
            if let message { completion?(.failure(CameraRecorderFailure(message: message))) } else { completion?(.success(outputFileURL)) }
            completion = nil
        }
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

private struct CameraRecorderFailure: Error, LocalizedError { let message: String; var errorDescription: String? { message } }

