import Foundation

struct ScriptCaptionTimingService: Sendable {
    func makeCaptions(script: String, duration: TimeInterval, events: [PrompterPlaybackEvent]) -> CaptionDocument {
        let paragraphs = script.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return CaptionDocument() }
        let totalWords = max(1, paragraphs.reduce(0) { $0 + wordCount($1) })
        let anchors = playbackAnchors(duration: max(duration, 0.1), events: events)
        var consumedWords = 0
        let segments = paragraphs.enumerated().map { order, paragraph -> CaptionSegment in
            let startPosition = Double(consumedWords) / Double(totalWords)
            consumedWords += wordCount(paragraph)
            let endPosition = Double(consumedWords) / Double(totalWords)
            let start = mediaTime(for: startPosition, anchors: anchors)
            let end = max(start + 0.05, mediaTime(for: endPosition, anchors: anchors))
            let tokens = paragraph.split(whereSeparator: \.isWhitespace).map(String.init)
            let wordDuration = (end - start) / Double(max(1, tokens.count))
            let words = tokens.enumerated().map { index, token in TimedCaptionWord(startTime: start + Double(index) * wordDuration, endTime: start + Double(index + 1) * wordDuration, text: token, order: index) }
            return CaptionSegment(startTime: start, endTime: min(max(0.1, duration), end), text: paragraph, order: order, timedWords: words)
        }
        return CaptionDocument(segments: segments)
    }

    func playbackAnchors(duration: TimeInterval, events: [PrompterPlaybackEvent]) -> [(time: TimeInterval, position: Double)] {
        let ordered = events.sorted { ($0.mediaTimestamp, $0.id.uuidString) < ($1.mediaTimestamp, $1.id.uuidString) }
        let endTime = max(0.1, duration)
        var speed = 1.0
        var isPlaying = false
        var previousTime = 0.0
        var units = 0.0
        var raw: [(TimeInterval, Double, Double?)] = [(0, 0, 0)]
        for event in ordered {
            let time = min(endTime, max(previousTime, event.mediaTimestamp))
            if isPlaying { units += (time - previousTime) * max(0.001, speed) }
            if event.kind == .started || event.kind == .resumed { isPlaying = true }
            if event.kind == .paused || event.kind == .stopped { isPlaying = false }
            if let newSpeed = event.speed, event.kind == .scrollSpeedChanged || event.kind == .started || event.kind == .resumed { speed = max(0.001, newSpeed) }
            raw.append((time, units, event.scriptPosition)); previousTime = time
        }
        if isPlaying { units += (endTime - previousTime) * max(0.001, speed) }
        let totalUnits = max(0.001, units)
        var anchors = raw.map { item in (time: item.0, position: item.2 ?? min(1, max(0, item.1 / totalUnits))) }
        anchors.append((endTime, 1))
        anchors.sort { ($0.time, $0.position) < ($1.time, $1.position) }
        var lastPosition = 0.0
        return anchors.map { anchor in lastPosition = max(lastPosition, anchor.position); return (anchor.time, min(1, lastPosition)) }
    }

    private func mediaTime(for position: Double, anchors: [(time: TimeInterval, position: Double)]) -> TimeInterval {
        let target = min(1, max(0, position))
        guard let upperIndex = anchors.firstIndex(where: { $0.position >= target }) else { return anchors.last?.time ?? 0 }
        guard upperIndex > 0 else { return anchors[upperIndex].time }
        let lower = anchors[upperIndex - 1], upper = anchors[upperIndex]
        guard upper.position > lower.position else { return upper.time }
        return lower.time + (upper.time - lower.time) * (target - lower.position) / (upper.position - lower.position)
    }
    private func wordCount(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }
}
