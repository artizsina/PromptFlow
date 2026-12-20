import Foundation

enum CaptionExportError: Error, Equatable, LocalizedError {
    case noSegments
    case invalidTiming(segment: Int)
    var errorDescription: String? { switch self { case .noSegments: "Add at least one caption before exporting."; case let .invalidTiming(segment): "Caption \(segment) has invalid timing." } }
}

struct CaptionExporter: Sendable {
    func validate(_ document: CaptionDocument) -> CaptionExportError? {
        let segments = document.orderedSegments
        guard !segments.isEmpty else { return .noSegments }
        for (index, segment) in segments.enumerated() where segment.endTime <= segment.startTime { return .invalidTiming(segment: index + 1) }
        return nil
    }

    func srt(_ document: CaptionDocument) throws -> String {
        if let error = validate(document) { throw error }
        return document.orderedSegments.enumerated().map { index, segment in "\(index + 1)\n\(timestamp(segment.startTime, separator: ",")) --> \(timestamp(segment.endTime, separator: ","))\n\(segment.text.trimmingCharacters(in: .whitespacesAndNewlines))" }.joined(separator: "\n\n") + "\n"
    }

    func webVTT(_ document: CaptionDocument) throws -> String {
        if let error = validate(document) { throw error }
        let cues = document.orderedSegments.map { segment in "\(timestamp(segment.startTime, separator: ".")) --> \(timestamp(segment.endTime, separator: "."))\n\(segment.text.trimmingCharacters(in: .whitespacesAndNewlines))" }.joined(separator: "\n\n")
        return "WEBVTT\n\n\(cues)\n"
    }

    private func timestamp(_ interval: TimeInterval, separator: Character) -> String {
        let milliseconds = Int((max(0, interval) * 1000).rounded())
        let hours = milliseconds / 3_600_000
        let minutes = milliseconds / 60_000 % 60
        let seconds = milliseconds / 1_000 % 60
        let remainder = milliseconds % 1_000
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds) + String(separator) + String(format: "%03d", remainder)
    }
}

struct CaptionSubtitleParser: Sendable {
    func parseSRT(_ text: String) -> CaptionDocument { parse(text, webVTT: false) }
    func parseWebVTT(_ text: String) -> CaptionDocument { parse(text.replacingOccurrences(of: "WEBVTT", with: ""), webVTT: true) }

    private func parse(_ text: String, webVTT: Bool) -> CaptionDocument {
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        var segments: [CaptionSegment] = []
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timingIndex = lines.firstIndex(where: { $0.contains(" --> ") }) else { continue }
            let parts = lines[timingIndex].components(separatedBy: " --> ")
            guard parts.count == 2, let start = timestamp(parts[0]), let end = timestamp(parts[1]), end > start else { continue }
            let caption = lines.dropFirst(timingIndex + 1).joined(separator: "\n")
            guard !caption.isEmpty else { continue }
            segments.append(CaptionSegment(startTime: start, endTime: end, text: caption, order: segments.count, timingStatus: .needsReview))
        }
        return CaptionDocument(segments: segments)
    }

    private func timestamp(_ value: String) -> TimeInterval? {
        let normalized = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ":")
        guard parts.count >= 2 else { return nil }
        let seconds = Double(parts.last ?? "") ?? 0
        let minutes = Double(parts.dropLast().last ?? "") ?? 0
        let hours = parts.count == 3 ? Double(parts.first ?? "") ?? 0 : 0
        return hours * 3600 + minutes * 60 + seconds
    }
}
