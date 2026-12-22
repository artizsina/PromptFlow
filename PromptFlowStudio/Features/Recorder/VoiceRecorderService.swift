@preconcurrency import AVFoundation
import Foundation
import Observation

/// What the record screen needs from whatever records the take: the camera, or the microphone alone.
@MainActor protocol TakeRecorder: AnyObject {
    var state: CameraRecorderState { get }
    /// The file type a take is saved as.
    var fileExtension: String { get }
    func prepare() async
    func startRecording(to url: URL, completion: @escaping (Result<RecordedTake, Error>) -> Void)
    func stopRecording()
    func stopSession()
}

extension CameraRecorderService: TakeRecorder {
    var fileExtension: String { "mov" }
}

/// Records the presenter's voice only, while the script scrolls, for podcasts and voice-overs.
@MainActor @Observable final class VoiceRecorderService: NSObject, TakeRecorder, AVAudioRecorderDelegate {
    private(set) var state: CameraRecorderState = .idle
    /// How loud the microphone is right now, from 0 (silent) to 1, for the level meter.
    private(set) var level: Double = 0
    let fileExtension = "m4a"
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var completion: ((Result<RecordedTake, Error>) -> Void)?
    @ObservationIgnored private var meterTimer: Timer?

    func prepare() async {
        if case .ready = state { return }
        state = .requestingPermission
        let allowed: Bool = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
        guard allowed else { state = .denied("Microphone access is required to record your voice. Turn it on in Settings."); return }
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { state = .failed("The microphone could not be started: \(error.localizedDescription)"); return }
        #endif
        state = .ready
    }

    func startRecording(to url: URL, completion: @escaping (Result<RecordedTake, Error>) -> Void) {
        guard state == .ready else { return }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record() else { state = .failed("Recording could not start."); return }
            self.recorder = recorder; self.completion = completion; state = .recording
            meterTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateLevel() }
            }
        } catch { state = .failed(error.localizedDescription) }
    }

    func stopRecording() {
        guard let recorder, recorder.isRecording else { return }
        state = .finishing
        let duration = recorder.currentTime
        recorder.stop()
        finish(url: recorder.url, duration: duration, success: true)
    }

    func stopSession() {
        recorder?.stop()
        meterTimer?.invalidate(); meterTimer = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func updateLevel() {
        guard let recorder, recorder.isRecording else { level = 0; return }
        recorder.updateMeters()
        // Power is in decibels, about -60 (silence) to 0 (loudest).
        level = max(0, min(1, (Double(recorder.averagePower(forChannel: 0)) + 60) / 60))
    }

    private func finish(url: URL, duration: TimeInterval, success: Bool) {
        meterTimer?.invalidate(); meterTimer = nil; level = 0
        let completion = self.completion
        self.completion = nil; recorder = nil; state = .ready
        if success { completion?(.success(RecordedTake(url: url, duration: duration, note: nil))) }
        else { completion?(.failure(CocoaError(.fileWriteUnknown))) }
    }

    /// Called if recording stops on its own, such as when a phone call takes over the microphone.
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor in
            guard self.completion != nil else { return }
            let duration = (try? await AVURLAsset(url: url).load(.duration).seconds) ?? 0
            self.finish(url: url, duration: duration, success: flag || duration > 0)
        }
    }
}
