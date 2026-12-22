import Foundation
import Observation

@MainActor @Observable final class RecordingViewModel {
    let recorder: CameraRecorderService
    let tracker: PrompterPlaybackTracker
    private let projectID: UUID
    private let scriptID: UUID
    private let scriptSnapshot: String
    private var startedAt: Date?
    private var finalSpeed = 0.0
    private var finalPosition = 0.0
    private(set) var completedSession: RecordingSession?
    private(set) var errorMessage: String?

    init(projectID: UUID, scriptID: UUID, scriptSnapshot: String, tracker: PrompterPlaybackTracker, recorder: CameraRecorderService = CameraRecorderService()) {
        self.projectID = projectID; self.scriptID = scriptID; self.scriptSnapshot = scriptSnapshot; self.tracker = tracker; self.recorder = recorder
    }

    func prepare() async { await recorder.prepare() }
    func start(speed: Double, position: Double) {
        do {
            let url = try recordingURL(); startedAt = .now; finalSpeed = speed; finalPosition = position; tracker.begin(position: position, speed: speed)
            recorder.startRecording(to: url) { [weak self] result in
                guard let self else { return }
                switch result {
                case let .success(take): errorMessage = take.note; complete(take, speed: finalSpeed, position: finalPosition)
                case let .failure(error): errorMessage = "The take could not be saved: \(error.localizedDescription)"
                }
            }
        } catch { errorMessage = error.localizedDescription }
    }
    func stop(speed: Double, position: Double) { finalSpeed = speed; finalPosition = position; recorder.stopRecording() }

    private func complete(_ take: RecordedTake, speed: Double, position: Double) {
        let start = startedAt ?? .now
        let duration = take.duration > 0 ? take.duration : max(0, Date.now.timeIntervalSince(start))
        completedSession = RecordingSession(projectID: projectID, scriptID: scriptID, videoReference: take.url.path, recordingStartedAt: start, duration: duration, scriptSnapshot: scriptSnapshot, playbackEvents: tracker.finish(position: position, speed: speed))
    }
    private func recordingURL() throws -> URL {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("PromptFlowStudio/Media", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
    }
}
