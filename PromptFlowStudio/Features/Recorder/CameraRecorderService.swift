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
            guard let cameraDevice = AVCaptureDevice.default(for: .video), let audioDevice = AVCaptureDevice.default(for: .audio) else { state = .failed("A camera or microphone is not available."); return }
            let cameraInput = try AVCaptureDeviceInput(device: cameraDevice), audioInput = try AVCaptureDeviceInput(device: audioDevice)
            guard captureSession.canAddInput(cameraInput), captureSession.canAddInput(audioInput), captureSession.canAddOutput(movieOutput) else { state = .failed("The recording session could not be configured."); return }
            captureSession.addInput(cameraInput); captureSession.addInput(audioInput); captureSession.addOutput(movieOutput)
            configured = true; captureSession.startRunning(); state = .ready
        } catch { state = .failed(error.localizedDescription) }
    }

    func startRecording(to url: URL, completion: @escaping (Result<URL, Error>) -> Void) {
        guard state == .ready else { return }
        self.completion = completion; state = .recording; movieOutput.startRecording(to: url, recordingDelegate: self)
    }
    func stopRecording() { guard movieOutput.isRecording else { return }; state = .finishing; movieOutput.stopRecording() }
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

