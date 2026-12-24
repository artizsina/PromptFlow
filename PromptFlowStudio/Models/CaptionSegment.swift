import Foundation

struct TimedCaptionWord: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var startTime: TimeInterval
    var endTime: TimeInterval
    var text: String
    var confidence: Double?
    var order: Int

    init(id: UUID = UUID(), startTime: TimeInterval, endTime: TimeInterval, text: String, confidence: Double? = nil, order: Int) {
        self.id = id
        self.startTime = max(0, startTime)
        self.endTime = max(self.startTime, endTime)
        self.text = text
        self.confidence = confidence.map { min(1, max(0, $0)) }
        self.order = order
    }

    func contains(_ time: TimeInterval) -> Bool { time >= startTime && time < endTime }
}

enum CaptionSegmentSource: String, Codable, CaseIterable, Sendable { case prompterScript, autoCaption, importedSubtitle, manual }
enum CaptionAnimationOverride: String, Codable, CaseIterable, Sendable { case global, none, fade, pop }

struct CaptionStyleOverride: Codable, Equatable, Sendable {
    var presetID: UUID?
    var fontSize: Double?
    var textColor: CaptionColor?
    init(presetID: UUID? = nil, fontSize: Double? = nil, textColor: CaptionColor? = nil) { self.presetID = presetID; self.fontSize = fontSize; self.textColor = textColor }
}

struct CaptionSegment: Codable, Equatable, Identifiable, Sendable {
    enum TimingStatus: String, Codable, Sendable { case aligned, needsReview }

    var id: UUID
    var startTime: TimeInterval
    var endTime: TimeInterval
    var text: String
    var confidence: Double?
    var order: Int
    var timedWords: [TimedCaptionWord]
    var source: CaptionSegmentSource
    var styleOverride: CaptionStyleOverride?
    var animationOverride: CaptionAnimationOverride
    private(set) var timingStatus: TimingStatus

    init(id: UUID = UUID(), startTime: TimeInterval, endTime: TimeInterval, text: String, confidence: Double? = nil, order: Int, timedWords: [TimedCaptionWord] = [], source: CaptionSegmentSource = .manual, styleOverride: CaptionStyleOverride? = nil, animationOverride: CaptionAnimationOverride = .global, timingStatus: TimingStatus = .aligned) {
        self.id = id
        self.startTime = max(0, startTime)
        self.endTime = max(self.startTime, endTime)
        self.text = text
        self.confidence = confidence.map { min(1, max(0, $0)) }
        self.order = order
        self.timedWords = timedWords.sorted { ($0.order, $0.startTime) < ($1.order, $1.startTime) }
        self.source = source
        self.styleOverride = styleOverride
        self.animationOverride = animationOverride
        self.timingStatus = timingStatus
    }

    var duration: TimeInterval { endTime - startTime }
    var sortOrder: Int {
        get { order }
        set { order = newValue }
    }
    func contains(_ time: TimeInterval) -> Bool { time >= startTime && time < endTime }

    mutating func updateTranscript(_ newText: String) {
        guard newText != text else { return }
        text = newText
        guard !timedWords.isEmpty else { return }
        // Keep each word lighting up as it is said: the words take over the times of the words they replace.
        let tokens = newText.split(whereSeparator: \.isWhitespace).map(String.init)
        let old = timedWords.sorted { $0.order < $1.order }
        if tokens.isEmpty { timedWords = []; return }
        if tokens.count == old.count {
            timedWords = zip(old, tokens).enumerated().map { index, pair in var word = pair.0; word.text = pair.1; word.order = index; return word }
        } else {
            // A word added or taken out: the new words share the time the old ones took, by length.
            let start = old.first?.startTime ?? startTime, end = max(start + 0.05, old.last?.endTime ?? endTime)
            let weights = tokens.map { Double(max(1, $0.count)) }, total = weights.reduce(0, +)
            var cursor = start
            timedWords = tokens.enumerated().map { index, token in
                let length = (end - start) * weights[index] / total
                defer { cursor += length }
                return TimedCaptionWord(startTime: cursor, endTime: cursor + length, text: token, confidence: nil, order: index)
            }
        }
        timingStatus = .aligned
    }

    private enum CodingKeys: String, CodingKey { case id, startTime, endTime, text, confidence, order, timedWords, source, styleOverride, animationOverride, timingStatus }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id); startTime = try values.decode(TimeInterval.self, forKey: .startTime); endTime = try values.decode(TimeInterval.self, forKey: .endTime); text = try values.decode(String.self, forKey: .text); confidence = try values.decodeIfPresent(Double.self, forKey: .confidence); order = try values.decode(Int.self, forKey: .order); timedWords = try values.decodeIfPresent([TimedCaptionWord].self, forKey: .timedWords) ?? []; source = try values.decodeIfPresent(CaptionSegmentSource.self, forKey: .source) ?? .manual; styleOverride = try values.decodeIfPresent(CaptionStyleOverride.self, forKey: .styleOverride); animationOverride = try values.decodeIfPresent(CaptionAnimationOverride.self, forKey: .animationOverride) ?? .global; timingStatus = try values.decodeIfPresent(TimingStatus.self, forKey: .timingStatus) ?? .aligned
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id); try values.encode(startTime, forKey: .startTime); try values.encode(endTime, forKey: .endTime); try values.encode(text, forKey: .text); try values.encodeIfPresent(confidence, forKey: .confidence); try values.encode(order, forKey: .order); try values.encode(timedWords, forKey: .timedWords); try values.encode(source, forKey: .source); try values.encodeIfPresent(styleOverride, forKey: .styleOverride); try values.encode(animationOverride, forKey: .animationOverride); try values.encode(timingStatus, forKey: .timingStatus)
    }
}

struct CaptionDocument: Codable, Equatable, Sendable {
    var segments: [CaptionSegment]

    init(segments: [CaptionSegment] = []) { self.segments = segments }
    var orderedSegments: [CaptionSegment] { segments.sorted { ($0.startTime, $0.order, $0.id.uuidString) < ($1.startTime, $1.order, $1.id.uuidString) } }
    var duration: TimeInterval { orderedSegments.map(\.endTime).max() ?? 0 }
    func segment(at time: TimeInterval) -> CaptionSegment? { orderedSegments.first { $0.contains(time) } }
}

private extension String {
    var captionTokens: [String] { split(whereSeparator: \.isWhitespace).map { $0.lowercased() } }
}
