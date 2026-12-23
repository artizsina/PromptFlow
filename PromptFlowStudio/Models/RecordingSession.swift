import Foundation
import SwiftData

@Model final class RecordingSession {
    @Attribute(.unique) var id: UUID
    var projectID: UUID?
    var scriptID: UUID?
    var videoReference: String?
    var createdAt: Date
    var recordingStartedAt: Date
    var duration: TimeInterval
    var scriptSnapshot: String
    var playbackEventsData: Data
    var captionSourceRaw: String
    var captionTrackData: Data?
    var rawTranscriptData: Data?
    var transcriptionStatusRaw: String
    var alignmentStatusRaw: String
    /// When each script word was said while recording, heard live. Empty for older takes.
    var spokenWordsData: Data?
    /// This take's own look, green screen and background. Each take starts plain.
    var videoEffectsData: Data?

    init(id: UUID = UUID(), projectID: UUID? = nil, scriptID: UUID? = nil, videoReference: String? = nil, createdAt: Date = .now, recordingStartedAt: Date = .now, duration: TimeInterval = 0, scriptSnapshot: String = "", playbackEvents: [PrompterPlaybackEvent] = [], captionSource: CaptionSource = .none, captionTrack: CaptionTrack? = nil, rawTranscript: CaptionDocument? = nil, transcriptionStatus: TranscriptionStatus = .notRequested, alignmentStatus: CaptionAlignmentStatus = .notRequested) {
        self.id = id; self.projectID = projectID; self.scriptID = scriptID; self.videoReference = videoReference; self.createdAt = createdAt; self.recordingStartedAt = recordingStartedAt; self.duration = max(0, duration); self.scriptSnapshot = scriptSnapshot
        self.playbackEventsData = Self.encode(playbackEvents) ?? Data(); self.captionSourceRaw = captionSource.rawValue; self.captionTrackData = captionTrack.flatMap(Self.encode); self.rawTranscriptData = rawTranscript.flatMap(Self.encode); self.transcriptionStatusRaw = transcriptionStatus.rawValue; self.alignmentStatusRaw = alignmentStatus.rawValue
    }

    var playbackEvents: [PrompterPlaybackEvent] {
        get { (try? JSONDecoder().decode([PrompterPlaybackEvent].self, from: playbackEventsData))?.sorted { ($0.mediaTimestamp, $0.id.uuidString) < ($1.mediaTimestamp, $1.id.uuidString) } ?? [] }
        set { playbackEventsData = Self.encode(newValue) ?? Data() }
    }
    var captionSource: CaptionSource {
        get { CaptionSource(rawValue: captionSourceRaw) ?? .none }
        set { captionSourceRaw = newValue.rawValue }
    }
    var captionTrack: CaptionTrack? {
        get { captionTrackData.flatMap { try? JSONDecoder().decode(CaptionTrack.self, from: $0) } }
        set { captionTrackData = newValue.flatMap(Self.encode); captionSource = newValue?.source ?? .none }
    }
    var transcriptionStatus: TranscriptionStatus {
        get { TranscriptionStatus(rawValue: transcriptionStatusRaw) ?? .notRequested }
        set { transcriptionStatusRaw = newValue.rawValue }
    }
    var rawTranscript: CaptionDocument? {
        get { rawTranscriptData.flatMap { try? JSONDecoder().decode(CaptionDocument.self, from: $0) } }
        set { rawTranscriptData = newValue.flatMap(Self.encode) }
    }
    var alignmentStatus: CaptionAlignmentStatus {
        get { CaptionAlignmentStatus(rawValue: alignmentStatusRaw) ?? .notRequested }
        set { alignmentStatusRaw = newValue.rawValue }
    }
    var videoEffects: VideoEffects {
        get { videoEffectsData.flatMap { try? JSONDecoder().decode(VideoEffects.self, from: $0) } ?? VideoEffects() }
        set { videoEffectsData = newValue.isEmpty ? nil : Self.encode(newValue) }
    }
    var spokenWords: [TimedCaptionWord] {
        get { spokenWordsData.flatMap { try? JSONDecoder().decode([TimedCaptionWord].self, from: $0) } ?? [] }
        set { spokenWordsData = newValue.isEmpty ? nil : Self.encode(newValue) }
    }
    var videoURL: URL? { videoReference.map { Self.resolveVideo(at: URL(fileURLWithPath: $0)) } }

    /// iOS moves the app's container when the app is updated, so a stored absolute path can go stale while the file is still in the media folder.
    static func resolveVideo(at stored: URL, in directory: URL = URL.applicationSupportDirectory.appending(path: "PromptFlowStudio/Media")) -> URL {
        guard !FileManager.default.fileExists(atPath: stored.path) else { return stored }
        let current = directory.appendingPathComponent(stored.lastPathComponent)
        return FileManager.default.fileExists(atPath: current.path) ? current : stored
    }

    func resetCaptionsFromScript(using service: ScriptCaptionTimingService = ScriptCaptionTimingService()) {
        captionTrack = CaptionTrack(source: .prompterScript, document: service.makeCaptions(script: scriptSnapshot, duration: duration, events: playbackEvents))
    }

    private static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }
}
