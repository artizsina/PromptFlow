import Foundation

enum PrompterPlaybackEventKind: String, Codable, CaseIterable, Sendable {
    case started, paused, resumed, stopped, scrollSpeedChanged, manualScroll, scriptPositionChanged
}

struct PrompterPlaybackEvent: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var kind: PrompterPlaybackEventKind
    var mediaTimestamp: TimeInterval
    var scriptPosition: Double?
    var speed: Double?

    init(id: UUID = UUID(), kind: PrompterPlaybackEventKind, mediaTimestamp: TimeInterval, scriptPosition: Double? = nil, speed: Double? = nil) {
        self.id = id
        self.kind = kind
        self.mediaTimestamp = max(0, mediaTimestamp)
        self.scriptPosition = scriptPosition.map { min(1, max(0, $0)) }
        self.speed = speed.map { max(0, $0) }
    }
}

