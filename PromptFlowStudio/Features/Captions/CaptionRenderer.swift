import Foundation

struct RenderableCaptionWord: Equatable, Sendable, Identifiable {
    var id: UUID
    var text: String
    var isHighlighted: Bool
    /// The word has already been said, for styles that show words as they are spoken.
    var isSpoken = false
}

struct RenderableCaptionLine: Equatable, Sendable, Identifiable {
    var id: Int
    var words: [RenderableCaptionWord]
    var isHighlighted: Bool
    var text: String { words.map(\.text).joined(separator: " ") }
}

struct RenderableCaptionState: Equatable, Sendable {
    var segmentID: UUID?
    var lines: [RenderableCaptionLine]
    var preset: CaptionPreset
    static func empty(preset: CaptionPreset) -> RenderableCaptionState { RenderableCaptionState(segmentID: nil, lines: [], preset: preset) }
}

struct CaptionRenderer: Sendable {
    func render(document: CaptionDocument, at time: TimeInterval, preset: CaptionPreset) -> RenderableCaptionState {
        guard let segment = document.segment(at: time) else { return .empty(preset: preset) }
        var effectivePreset = preset
        if let override = segment.styleOverride { if let fontSize = override.fontSize { effectivePreset.fontSize = fontSize }; if let textColor = override.textColor { effectivePreset.textColor = textColor } }
        let tokens = capitalizedTokens(segment.text, style: effectivePreset.capitalization)
        let activeWordOrder = segment.timedWords.first(where: { $0.contains(time) })?.order
        let wordMode = effectivePreset.highlightMode == .word
        let words = tokens.enumerated().map { index, token in
            let timed = segment.timedWords.first(where: { $0.order == index })
            return RenderableCaptionWord(id: timed?.id ?? stableID(segmentID: segment.id, index: index), text: token, isHighlighted: wordMode && activeWordOrder == index, isSpoken: wordMode && (timed.map { $0.endTime <= time } ?? false))
        }
        let wrapped = wrap(words: words, maximumWordsPerLine: effectivePreset.maximumWordsPerLine, maximumLines: effectivePreset.lineMode == .oneLine ? 1 : 2)
        return RenderableCaptionState(segmentID: segment.id, lines: wrapped.enumerated().map { index, line in RenderableCaptionLine(id: index, words: line, isHighlighted: effectivePreset.highlightMode == .line) }, preset: effectivePreset)
    }

    func wrap(text: String, maximumWordsPerLine: Int, maximumLines: Int = 2) -> [String] {
        wrap(words: text.split(whereSeparator: \.isWhitespace).map { String($0) }, maximumWordsPerLine: maximumWordsPerLine, maximumLines: maximumLines).map { $0.joined(separator: " ") }
    }

    private func wrap<T>(words: [T], maximumWordsPerLine: Int, maximumLines: Int) -> [[T]] {
        guard !words.isEmpty, maximumLines > 0 else { return [] }
        let count = max(1, maximumWordsPerLine)
        var lines: [[T]] = []
        var index = 0
        while index < words.count && lines.count < maximumLines {
            let end = min(words.count, index + count)
            lines.append(Array(words[index..<end])); index = end
        }
        return lines
    }

    private func capitalizedTokens(_ text: String, style: CaptionCapitalization) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map { token in
            switch style { case .original: String(token); case .uppercase: token.uppercased(); case .lowercase: token.lowercased() }
        }
    }

    private func stableID(segmentID: UUID, index: Int) -> UUID {
        var bytes = segmentID.uuid
        bytes.15 ^= UInt8(truncatingIfNeeded: index)
        return UUID(uuid: bytes)
    }
}
