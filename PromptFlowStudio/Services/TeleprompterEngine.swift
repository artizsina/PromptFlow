import Foundation
import Observation

enum TeleprompterState: Equatable { case idle, countingDown(Int), playing, paused, finished }

@MainActor @Observable final class TeleprompterEngine {
    private(set) var state: TeleprompterState = .idle
    private(set) var offset: Double = 0
    var speed: Double = 42
    /// Applied when playback starts from idle or finished. Resuming from pause is immediate.
    var countdownSeconds: Int = 0
    var maximumOffset: Double = 0 { didSet { offset = min(max(0, offset), max(0, maximumOffset)) } }
    private var countdownTask: Task<Void, Never>?

    func start(countdown: Int = 0) {
        cancelCountdown()
        guard maximumOffset > 0 else { state = .finished; return }
        if offset >= maximumOffset { offset = 0 }
        guard countdown > 0 else { state = .playing; return }
        state = .countingDown(countdown)
        countdownTask = Task { [weak self] in
            guard let self else { return }
            for remaining in stride(from: countdown, through: 1, by: -1) {
                guard !Task.isCancelled else { return }
                state = .countingDown(remaining)
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            state = .playing
        }
    }

    func pause() {
        if case .countingDown = state { cancelCountdown() }
        if state == .playing { state = .paused }
    }
    func resume() { if state == .paused { state = .playing } }
    func toggle() {
        switch state {
        case .playing, .countingDown: pause()
        case .paused: resume()
        case .idle, .finished: start(countdown: countdownSeconds)
        }
    }
    func restart() { cancelCountdown(); offset = 0; state = .idle }
    func stop() { cancelCountdown(); state = .idle }
    func cancelCountdown() { countdownTask?.cancel(); countdownTask = nil; if case .countingDown = state { state = .idle } }

    func advance(by elapsed: TimeInterval) {
        guard state == .playing, elapsed > 0 else { return }
        offset = min(maximumOffset, offset + speed * elapsed)
        if offset >= maximumOffset { state = .finished }
    }

    func manuallyPosition(at value: Double) {
        if state == .playing { state = .paused }
        offset = min(max(0, value), maximumOffset)
    }
}

enum CapabilityAvailability: Equatable, Sendable { case available, unavailable(reason: String) }
struct ImportExportService { let availability: CapabilityAvailability = .unavailable(reason: "Import and export arrive in a later release.") }
struct SpeechTrackingService { let availability: CapabilityAvailability = .unavailable(reason: "Speech tracking is not yet implemented.") }
struct RemoteControlService { let availability: CapabilityAvailability = .unavailable(reason: "Remote control is not yet implemented.") }
