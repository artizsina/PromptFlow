import Foundation

/// Makes a take's first captions as soon as it is recorded, from the script it was read from.
enum TakeCaptionMaker {
    /// The script as captions, timed to the words heard while recording when there are enough of them. Nil without a script.
    static func captions(for session: RecordingSession) -> CaptionTrack? {
        guard !session.scriptSnapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, session.duration > 0 else { return nil }
        var timed = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents)
        let spoken = session.spokenWords
        if spoken.count >= 2 { timed = ScriptAlignmentService().align(scriptDocument: timed, recognizedWords: spoken).document }
        let document = CaptionSegmentationService().segment(document: timed, settings: CaptionSegmentationSettings(), source: .prompterScript)
        guard !document.segments.isEmpty else { return nil }
        return CaptionTrack(videoID: session.id, source: spoken.count >= 2 ? .alignedPrompterScript : .prompterScript, document: document, languageCode: Locale.current.identifier)
    }
}
