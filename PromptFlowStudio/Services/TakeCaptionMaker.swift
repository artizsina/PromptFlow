import Foundation

/// Makes a take's captions from the script it was read from, keeping only the part of the script that was said.
enum TakeCaptionMaker {
    /// A normal speaking pace, used to guess how much of the script a take covers when no words were heard.
    static let wordsPerSecond = 2.5
    /// Faster than almost anyone reads aloud: a script that fits the take at this pace is assumed to be read in full.
    static let fastWordsPerSecond = 3.5

    /// The script as captions, timed to the words heard while recording when there are enough of them. Nil without a script.
    static func captions(for session: RecordingSession) -> CaptionTrack? {
        guard !session.scriptSnapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, session.duration > 0 else { return nil }
        let made = scriptCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents, spoken: session.spokenWords, settings: CaptionSegmentationSettings())
        guard !made.document.segments.isEmpty else { return nil }
        return CaptionTrack(videoID: session.id, source: made.aligned ? .alignedPrompterScript : .prompterScript, document: made.document, languageCode: Locale.current.identifier)
    }

    /// Captions from the script for a take of `duration` seconds.
    /// With words heard while recording, the script is timed to them and stops at the last word said.
    /// Without them, a script too long for the take is cut to what fits at a normal pace, instead of being squeezed into it.
    static func scriptCaptions(script: String, duration: TimeInterval, events: [PrompterPlaybackEvent], spoken: [TimedCaptionWord], settings: CaptionSegmentationSettings) -> (document: CaptionDocument, aligned: Bool) {
        let timing = ScriptCaptionTimingService()
        if !spoken.isEmpty {
            let timed = timing.makeCaptions(script: script, duration: duration, events: events)
            let aligned = ScriptAlignmentService().align(scriptDocument: timed, recognizedWords: spoken).document
            if let said = keepingSaidWords(of: aligned, duration: duration) {
                return (CaptionSegmentationService().segment(document: said, settings: settings, source: .prompterScript), true)
            }
        }
        let wordCount = script.split(whereSeparator: \.isWhitespace).count
        let timed: CaptionDocument
        if Double(wordCount) <= max(1, duration * fastWordsPerSecond) {
            timed = timing.makeCaptions(script: script, duration: duration, events: events)
        } else {
            // The prompter's positions refer to the whole script, so the shortened script is spread evenly instead.
            timed = timing.makeCaptions(script: leadingWords(of: script, count: max(1, Int((duration * wordsPerSecond).rounded()))), duration: duration, events: [])
        }
        return (CaptionSegmentationService().segment(document: timed, settings: settings, source: .prompterScript), false)
    }

    /// The aligned script up to its last matched word. Lines between matched lines share the time between them.
    /// Nil when no word matched.
    static func keepingSaidWords(of document: CaptionDocument, duration: TimeInterval) -> CaptionDocument? {
        var segments = document.orderedSegments
        guard let last = segments.lastIndex(where: { !$0.timedWords.isEmpty }) else { return nil }
        segments = Array(segments[...last])
        // The last line ends at its last word said.
        let lastSaid = segments[last].timedWords.map(\.order).max() ?? 0
        let tokens = segments[last].text.split(whereSeparator: \.isWhitespace).map(String.init)
        if lastSaid + 1 < tokens.count { segments[last].text = tokens[...lastSaid].joined(separator: " ") }

        // Lines with no word heard sit in the gap between the lines around them, split by word count.
        var index = 0
        while index < segments.count {
            guard segments[index].timedWords.isEmpty else { index += 1; continue }
            let runStart = index
            while index < segments.count && segments[index].timedWords.isEmpty { index += 1 }
            let gapStart = runStart > 0 ? segments[runStart - 1].endTime : 0
            let gapEnd = index < segments.count ? segments[index].startTime : min(duration, gapStart + 1)
            let run = runStart..<index
            let counts = run.map { max(1, segments[$0].text.split(whereSeparator: \.isWhitespace).count) }
            let total = Double(counts.reduce(0, +))
            let span = max(0.1 * Double(run.count), gapEnd - gapStart)
            var cursor = gapStart
            for (offset, position) in run.enumerated() {
                let length = span * Double(counts[offset]) / total
                segments[position].startTime = cursor
                segments[position].endTime = cursor + length
                cursor += length
            }
        }
        return CaptionDocument(segments: segments)
    }

    /// Captions of what was actually said: every word heard, in order and at its time.
    /// Where a heard word is also in the script, at the same place in the order, the script's spelling is used,
    /// so names keep their capitals and lines keep their punctuation. Words said off the script stay as heard.
    static func saidWords(heard: [TimedCaptionWord], script: String) -> [TimedCaptionWord] {
        let scriptWords = script.split(whereSeparator: \.isWhitespace).map(String.init).filter { !matchKey($0).isEmpty }
        guard !heard.isEmpty, !scriptWords.isEmpty else { return heard }
        let a = heard.map { matchKey($0.text) }, b = scriptWords.map(matchKey)
        let n = a.count, m = b.count
        // Longest common run of words, kept in one flat table.
        var table = [Int32](repeating: 0, count: (n + 1) * (m + 1))
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                table[i * (m + 1) + j] = a[i] == b[j] && !a[i].isEmpty
                    ? table[(i + 1) * (m + 1) + j + 1] + 1
                    : max(table[(i + 1) * (m + 1) + j], table[i * (m + 1) + j + 1])
            }
        }
        var result = heard
        var i = 0, j = 0
        while i < n && j < m {
            if a[i] == b[j] && !a[i].isEmpty { result[i].text = scriptWords[j]; i += 1; j += 1 }
            else if table[(i + 1) * (m + 1) + j] >= table[i * (m + 1) + j + 1] { i += 1 }
            else { j += 1 }
        }
        return result
    }

    /// A word as compared with the script: lowercase letters and digits only.
    static func matchKey(_ word: String) -> String { String(word.lowercased().filter { $0.isLetter || $0.isNumber }) }

    private static func leadingWords(of script: String, count: Int) -> String {
        var remaining = count
        var lines: [String] = []
        for line in script.components(separatedBy: .newlines) {
            guard remaining > 0 else { break }
            let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
            if words.isEmpty { continue }
            lines.append(words.prefix(remaining).joined(separator: " "))
            remaining -= min(remaining, words.count)
        }
        return lines.joined(separator: "\n")
    }
}
