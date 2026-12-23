import Foundation
import Speech
import Observation

/// Whether a take is recorded with the front camera or with the microphone alone.
enum RecordingMode: String, Sendable, Identifiable { case camera, voice; var id: Self { self } }

@MainActor @Observable final class RecordingViewModel {
    let mode: RecordingMode
    let recorder: any TakeRecorder
    /// Set in camera mode, for the live preview and the camera switch.
    let camera: CameraRecorderService?
    /// Set in voice mode, for the level meter.
    let voice: VoiceRecorderService?
    let tracker: PrompterPlaybackTracker
    /// Lights up each script word as it is said.
    let follower: LiveWordFollower
    private let projectID: UUID
    private let scriptID: UUID
    private let scriptSnapshot: String
    private var startedAt: Date?
    private var finalSpeed = 0.0
    private var finalPosition = 0.0
    private(set) var completedSession: RecordingSession?
    private(set) var errorMessage: String?

    init(projectID: UUID, scriptID: UUID, scriptSnapshot: String, tracker: PrompterPlaybackTracker, mode: RecordingMode = .camera) {
        self.projectID = projectID; self.scriptID = scriptID; self.scriptSnapshot = scriptSnapshot; self.tracker = tracker; self.mode = mode
        follower = LiveWordFollower(script: scriptSnapshot)
        switch mode {
        case .camera: let camera = CameraRecorderService(); self.camera = camera; voice = nil; recorder = camera
        case .voice: let voice = VoiceRecorderService(); self.voice = voice; camera = nil; recorder = voice
        }
    }

    func prepare() async {
        await recorder.prepare()
        // Ask now, before recording, so the question never interrupts a take.
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined { _ = await SpeechTranscriptionService().requestAuthorization() }
    }
    func start(speed: Double, position: Double) {
        do {
            let url = try recordingURL(); startedAt = .now; finalSpeed = speed; finalPosition = position; tracker.begin(position: position, speed: speed)
            follower.start(tap: camera?.audioTap)
            recorder.startRecording(to: url) { [weak self] result in
                guard let self else { return }
                switch result {
                case let .success(take): errorMessage = take.note; complete(take, speed: finalSpeed, position: finalPosition)
                case let .failure(error): errorMessage = "The take could not be saved: \(error.localizedDescription)"
                }
            }
        } catch { errorMessage = error.localizedDescription }
    }
    func stop(speed: Double, position: Double) { finalSpeed = speed; finalPosition = position; follower.stop(); recorder.stopRecording() }

    private func complete(_ take: RecordedTake, speed: Double, position: Double) {
        let start = startedAt ?? .now
        let duration = take.duration > 0 ? take.duration : max(0, Date.now.timeIntervalSince(start))
        completedSession = RecordingSession(projectID: projectID, scriptID: scriptID, videoReference: take.url.path, recordingStartedAt: start, duration: duration, scriptSnapshot: scriptSnapshot, playbackEvents: tracker.finish(position: position, speed: speed))
        completedSession?.spokenWords = follower.timedWords()
    }
    private func recordingURL() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("PromptFlowStudio/Media", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(recorder.fileExtension)
    }
}
