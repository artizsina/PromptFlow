import Foundation

struct ScriptAlignmentResult: Equatable, Sendable {
    var document: CaptionDocument
    var unalignedWordCount: Int
    var averageConfidence: Double
}

struct ScriptAlignmentService: Sendable {
    func align(scriptDocument: CaptionDocument, recognizedWords: [TimedCaptionWord]) -> ScriptAlignmentResult {
        let recognized = recognizedWords.sorted { ($0.startTime, $0.order) < ($1.startTime, $1.order) }
        var cursor = 0
        var misses = 0
        var confidenceTotal = 0.0
        var confidenceCount = 0
        let segments = scriptDocument.orderedSegments.map { segment -> CaptionSegment in
            let tokens = segment.text.split(whereSeparator: \.isWhitespace).map(String.init)
            var aligned: [TimedCaptionWord] = []
            for (order, token) in tokens.enumerated() {
                let matchIndex = recognized.indices.dropFirst(cursor).prefix(8).first { normalized(recognized[$0].text) == normalized(token) }
                if let matchIndex {
                    let match = recognized[matchIndex]
                    let confidence = match.confidence ?? 0.5
                    aligned.append(TimedCaptionWord(startTime: match.startTime, endTime: match.endTime, text: token, confidence: confidence, order: order))
                    confidenceTotal += confidence; confidenceCount += 1; cursor = matchIndex + 1
                } else { misses += 1 }
            }
            let start = aligned.first?.startTime ?? segment.startTime
            let end = aligned.last?.endTime ?? segment.endTime
            return CaptionSegment(id: segment.id, startTime: start, endTime: end, text: segment.text, confidence: aligned.isEmpty ? 0 : aligned.compactMap(\.confidence).reduce(0, +) / Double(aligned.count), order: segment.order, timedWords: aligned, timingStatus: aligned.count == tokens.count ? .aligned : .needsReview)
        }
        return ScriptAlignmentResult(document: CaptionDocument(segments: segments), unalignedWordCount: misses, averageConfidence: confidenceCount == 0 ? 0 : confidenceTotal / Double(confidenceCount))
    }
    private func normalized(_ value: String) -> String { value.lowercased().filter(\.isLetter) }
}
