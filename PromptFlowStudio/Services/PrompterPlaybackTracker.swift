import Foundation
import Observation

@MainActor @Observable final class PrompterPlaybackTracker {
    private(set) var events: [PrompterPlaybackEvent] = []
    private(set) var isTracking = false
    private var recordingStart: ContinuousClock.Instant?
    private let clock = ContinuousClock()
    private var lastPositionTimestamp: TimeInterval = -1

    func begin(position: Double = 0, speed: Double) {
        events = []; recordingStart = clock.now; isTracking = true; lastPositionTimestamp = -1
        record(.started, position: position, speed: speed)
    }

    func record(_ kind: PrompterPlaybackEventKind, position: Double? = nil, speed: Double? = nil) {
        guard let recordingStart else { return }
        let elapsed = recordingStart.duration(to: clock.now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        events.append(PrompterPlaybackEvent(kind: kind, mediaTimestamp: seconds, scriptPosition: position, speed: speed))
    }

    func recordPosition(_ position: Double) {
        guard isTracking, let recordingStart else { return }
        let elapsed = recordingStart.duration(to: clock.now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        guard seconds - lastPositionTimestamp >= 0.5 else { return }
        lastPositionTimestamp = seconds
        events.append(PrompterPlaybackEvent(kind: .scriptPositionChanged, mediaTimestamp: seconds, scriptPosition: position))
    }

    func finish(position: Double, speed: Double) -> [PrompterPlaybackEvent] {
        record(.stopped, position: position, speed: speed); recordingStart = nil; isTracking = false
        return events.sorted { ($0.mediaTimestamp, $0.id.uuidString) < ($1.mediaTimestamp, $1.id.uuidString) }
    }
}
