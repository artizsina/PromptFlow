import Foundation

struct RenderableCaptionWord: Equatable, Sendable, Identifiable {
    var id: UUID
    var text: String
    var isHighlighted: Bool
    /// The word has already been said, for styles that show words as they are spoken.
    var isSpoken = false
    /// How far the word has settled after popping in, from 0 (just appeared, biggest) to 1, for the One Word style.
    var settle: Double = 1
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
        if effectivePreset.effect == .single { return single(segment: segment, tokens: tokens, at: time, preset: effectivePreset) }
        let activeWordOrder = segment.timedWords.first(where: { $0.contains(time) })?.order
        let wordMode = effectivePreset.highlightMode == .word
        let words = tokens.enumerated().map { index, token in
            let timed = segment.timedWords.first(where: { $0.order == index })
            return RenderableCaptionWord(id: timed?.id ?? stableID(segmentID: segment.id, index: index), text: token, isHighlighted: wordMode && activeWordOrder == index, isSpoken: wordMode && (timed.map { $0.endTime <= time } ?? false))
        }
        let wrapped = wrap(words: words, maximumWordsPerLine: effectivePreset.maximumWordsPerLine, maximumLines: effectivePreset.lineMode == .oneLine ? 1 : 2)
        return RenderableCaptionState(segmentID: segment.id, lines: wrapped.enumerated().map { index, line in RenderableCaptionLine(id: index, words: line, isHighlighted: effectivePreset.highlightMode == .line) }, preset: effectivePreset)
    }

    /// How long a word takes to shrink from popped-in to its normal size.
    static let settleDuration = 0.12
    /// The steps the settle is drawn in, so saved videos draw each step once.
    static let settleSteps = 3

    /// Only the word being said, or nothing between words.
    private func single(segment: CaptionSegment, tokens: [String], at time: TimeInterval, preset: CaptionPreset) -> RenderableCaptionState {
        let times = Self.wordTimes(segment: segment, count: tokens.count)
        guard let index = times.firstIndex(where: { $0.start <= time && time < $0.end }) else { return RenderableCaptionState(segmentID: segment.id, lines: [], preset: preset) }
        let raw = min(1, max(0, (time - times[index].start) / Self.settleDuration))
        let settle = (raw * Double(Self.settleSteps)).rounded(.down) / Double(Self.settleSteps)
        let timed = segment.timedWords.first(where: { $0.order == index })
        let word = RenderableCaptionWord(id: timed?.id ?? stableID(segmentID: segment.id, index: index), text: tokens[index], isHighlighted: true, settle: settle)
        return RenderableCaptionState(segmentID: segment.id, lines: [RenderableCaptionLine(id: 0, words: [word], isHighlighted: false)], preset: preset)
    }

    /// When each word is said: its timed word where there is one, otherwise the line's time shared out by word length.
    static func wordTimes(segment: CaptionSegment, count: Int) -> [(start: TimeInterval, end: TimeInterval)] {
        guard count > 0 else { return [] }
        let timed = Dictionary(segment.timedWords.map { ($0.order, $0) }, uniquingKeysWith: { first, _ in first })
        if (0..<count).allSatisfy({ timed[$0] != nil }) { return (0..<count).map { (timed[$0]!.startTime, timed[$0]!.endTime) } }
        let tokens = segment.text.split(whereSeparator: \.isWhitespace)
        let weights = (0..<count).map { Double((tokens.indices.contains($0) ? tokens[$0].count : 1) + 2) }
        let total = weights.reduce(0, +), length = max(0, segment.endTime - segment.startTime)
        var start = segment.startTime
        return weights.map { weight in
            let end = start + length * weight / total
            defer { start = end }
            return (start, end)
        }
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
