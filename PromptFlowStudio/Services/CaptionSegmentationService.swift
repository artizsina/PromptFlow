import Foundation

struct CaptionSegmentationService: Sendable {
    private let fillers: Set<String> = ["um", "uh", "erm", "hmm"]

    func segment(words input: [TimedCaptionWord], settings: CaptionSegmentationSettings, source: CaptionSegmentSource = .autoCaption) -> CaptionDocument {
        let ordered = input.sorted { ($0.startTime, $0.order, $0.id.uuidString) < ($1.startTime, $1.order, $1.id.uuidString) }
        let words = ordered.filter { word in !(settings.removeFillerWords && !settings.preserveExactSpokenWords && fillers.contains(normalized(word.text))) }
        guard !words.isEmpty else { return CaptionDocument() }
        var groups: [[TimedCaptionWord]] = []
        var current: [TimedCaptionWord] = []
        for word in words {
            if shouldBreak(before: word, current: current, settings: settings) { groups.append(current); current = [] }
            current.append(word)
            if endsSentence(word.text), current.count >= 2 { groups.append(current); current = [] }
        }
        if !current.isEmpty { groups.append(current) }
        var previousEnd = 0.0
        let segments = groups.enumerated().map { order, group -> CaptionSegment in
            let start = max(previousEnd, group.first?.startTime ?? previousEnd)
            let end = max(start + 0.05, group.last?.endTime ?? start + 0.05)
            previousEnd = end
            let renderedWords = group.enumerated().map { index, word in TimedCaptionWord(id: word.id, startTime: word.startTime, endTime: word.endTime, text: settings.preservePunctuation ? word.text : strippedPunctuation(word.text), confidence: word.confidence, order: index) }
            let confidence = renderedWords.compactMap(\.confidence)
            return CaptionSegment(startTime: start, endTime: end, text: renderedWords.map(\.text).joined(separator: " "), confidence: confidence.isEmpty ? nil : confidence.reduce(0, +) / Double(confidence.count), order: order, timedWords: renderedWords, source: source, timingStatus: confidence.contains(where: { $0 < 0.55 }) ? .needsReview : .aligned)
        }
        return CaptionDocument(segments: segments)
    }

    func segment(document: CaptionDocument, settings: CaptionSegmentationSettings, source: CaptionSegmentSource) -> CaptionDocument {
        segment(words: timedWordsPreservingText(from: document), settings: settings, source: source)
    }

    private func shouldBreak(before word: TimedCaptionWord, current: [TimedCaptionWord], settings: CaptionSegmentationSettings) -> Bool {
        guard let first = current.first, let previous = current.last else { return false }
        if word.startTime - previous.endTime >= settings.silenceThreshold { return true }
        if word.endTime - first.startTime > settings.maxDuration { return true }
        if current.count >= settings.maxWords { return true }
        let prospectiveCharacters = current.reduce(0) { $0 + $1.text.count + 1 } + word.text.count
        if prospectiveCharacters > settings.maxCharacters * settings.maxLines { return true }
        if naturalBoundary(previous.text), current.count >= 2 { return true }
        return false
    }

    private func timedWordsPreservingText(from document: CaptionDocument) -> [TimedCaptionWord] {
        var result: [TimedCaptionWord] = []
        for segment in document.orderedSegments {
            let tokens = segment.text.split(whereSeparator: \.isWhitespace).map(String.init)
            let known = Dictionary(uniqueKeysWithValues: segment.timedWords.map { ($0.order, $0) })
            let unit = segment.duration / Double(max(1, tokens.count))
            for (index, token) in tokens.enumerated() {
                if let word = known[index] { result.append(TimedCaptionWord(id: word.id, startTime: word.startTime, endTime: word.endTime, text: token, confidence: word.confidence, order: result.count)) }
                else { result.append(TimedCaptionWord(startTime: segment.startTime + Double(index) * unit, endTime: segment.startTime + Double(index + 1) * unit, text: token, confidence: 0, order: result.count)) }
            }
        }
        return result
    }
    private func normalized(_ text: String) -> String { text.lowercased().filter(\.isLetter) }
    private func endsSentence(_ text: String) -> Bool { text.last.map { ".!?".contains($0) } ?? false }
    private func naturalBoundary(_ text: String) -> Bool { text.last.map { ",;:—".contains($0) } ?? false }
    private func strippedPunctuation(_ text: String) -> String { text.trimmingCharacters(in: .punctuationCharacters) }
}

