import Foundation
import Observation

@MainActor @Observable final class CaptionTimelineEditingService {
    private(set) var document: CaptionDocument
    private(set) var canUndo = false
    private(set) var canRedo = false
    let minimumDuration: TimeInterval
    private var undoStack: [CaptionDocument] = []
    private var redoStack: [CaptionDocument] = []
    private var originalText: [UUID: String] = [:]

    init(document: CaptionDocument = CaptionDocument(), minimumDuration: TimeInterval = 0.2) {
        self.document = document; self.minimumDuration = max(0.05, minimumDuration); rememberOriginalText(document)
    }

    /// Replaces every caption as one step that Undo can take back, unlike load, which starts a fresh history.
    func replaceAll(with document: CaptionDocument) { mutate { $0 = document } }
    func load(_ document: CaptionDocument) { self.document = normalized(document); undoStack = []; redoStack = []; rememberOriginalText(document); updateHistoryState() }
    func updateText(id: UUID, text: String) { mutate { document in guard let index = document.segments.firstIndex(where: { $0.id == id }) else { return }; document.segments[index].updateTranscript(text); document.segments[index].source = .manual } }
    func setStyleOverride(id: UUID, override: CaptionStyleOverride?, animation: CaptionAnimationOverride? = nil) { mutate { document in guard let index = document.segments.firstIndex(where: { $0.id == id }) else { return }; document.segments[index].styleOverride = override; if let animation { document.segments[index].animationOverride = animation } } }
    func resetText(id: UUID) { guard let text = originalText[id] else { return }; updateText(id: id, text: text) }

    func split(id: UUID, afterWord wordIndex: Int) {
        mutate { document in
            guard let index = document.orderedSegments.firstIndex(where: { $0.id == id }) else { return }
            let ordered = document.orderedSegments; let segment = ordered[index]
            let tokens = segment.text.split(whereSeparator: \.isWhitespace).map(String.init)
            let splitIndex = min(max(1, wordIndex + 1), max(1, tokens.count - 1))
            guard tokens.count > 1, splitIndex < tokens.count else { return }
            let splitTime = segment.timedWords.first(where: { $0.order == splitIndex })?.startTime ?? segment.startTime + segment.duration * Double(splitIndex) / Double(tokens.count)
            guard splitTime - segment.startTime >= minimumDuration, segment.endTime - splitTime >= minimumDuration else { return }
            let leftWords = segment.timedWords.filter { $0.order < splitIndex }.enumerated().map { offset, word in TimedCaptionWord(id: word.id, startTime: word.startTime, endTime: word.endTime, text: word.text, confidence: word.confidence, order: offset) }
            let rightWords = segment.timedWords.filter { $0.order >= splitIndex }.enumerated().map { offset, word in TimedCaptionWord(id: word.id, startTime: word.startTime, endTime: word.endTime, text: word.text, confidence: word.confidence, order: offset) }
            var left = segment; left.endTime = splitTime; left.text = tokens[..<splitIndex].joined(separator: " "); left.timedWords = leftWords
            var right = segment; right.id = UUID(); right.startTime = splitTime; right.text = tokens[splitIndex...].joined(separator: " "); right.timedWords = rightWords; right.order = segment.order + 1
            var replacement = ordered; replacement[index] = left; replacement.insert(right, at: index + 1); document.segments = replacement
        }
    }

    func mergePrevious(id: UUID) { merge(id: id, direction: -1) }
    func mergeNext(id: UUID) { merge(id: id, direction: 1) }
    func duplicate(id: UUID) { mutate { document in guard let sourceIndex = document.orderedSegments.firstIndex(where: { $0.id == id }) else { return }; var ordered = document.orderedSegments; let source = ordered[sourceIndex]; let shift = max(minimumDuration, source.duration); for index in (sourceIndex + 1)..<ordered.count { ordered[index].startTime += shift; ordered[index].endTime += shift }; var copy = source; copy.id = UUID(); copy.startTime = source.endTime; copy.endTime = source.endTime + shift; copy.source = .manual; ordered.insert(copy, at: sourceIndex + 1); document.segments = ordered } }
    /// A new, empty caption at `time`, in the pause it falls in, for words the voice captions missed.
    /// Returns its id, or nil when `time` is inside a caption or the pause is too short.
    @discardableResult func insertCaption(at time: TimeInterval, duration mediaDuration: TimeInterval) -> UUID? {
        let ordered = document.orderedSegments
        guard !ordered.contains(where: { $0.startTime <= time && time < $0.endTime }) else { return nil }
        let next = ordered.first { $0.startTime > time }?.startTime ?? max(mediaDuration, time + 2)
        let end = min(time + 2, next, mediaDuration > 0 ? mediaDuration : time + 2)
        guard end - time >= minimumDuration else { return nil }
        let segment = CaptionSegment(startTime: time, endTime: end, text: "", order: ordered.count, source: .manual)
        mutate { $0.segments.append(segment) }
        return segment.id
    }
    func delete(id: UUID) { mutate { $0.segments.removeAll { $0.id == id } } }

    func adjustStart(id: UUID, to value: TimeInterval) { mutate { document in var ordered = document.orderedSegments; guard let index = ordered.firstIndex(where: { $0.id == id }) else { return }; let lower = index > 0 ? ordered[index - 1].endTime : 0; ordered[index].startTime = min(ordered[index].endTime - minimumDuration, max(lower, value)); document.segments = ordered } }
    func adjustEnd(id: UUID, to value: TimeInterval) { mutate { document in var ordered = document.orderedSegments; guard let index = ordered.firstIndex(where: { $0.id == id }) else { return }; let upper = index + 1 < ordered.count ? ordered[index + 1].startTime : .greatestFiniteMagnitude; ordered[index].endTime = max(ordered[index].startTime + minimumDuration, min(upper, value)); document.segments = ordered } }
    func move(id: UUID, by delta: TimeInterval) { mutate { document in var ordered = document.orderedSegments; guard let index = ordered.firstIndex(where: { $0.id == id }) else { return }; let duration = ordered[index].duration; let lower = index > 0 ? ordered[index - 1].endTime : 0; let upper = index + 1 < ordered.count ? ordered[index + 1].startTime - duration : .greatestFiniteMagnitude; let start = min(upper, max(lower, ordered[index].startTime + delta)); ordered[index].startTime = start; ordered[index].endTime = start + duration; document.segments = ordered } }
    func moveOneFrame(id: UUID, direction: Int, frameRate: Double) { guard frameRate > 0 else { return }; move(id: id, by: Double(direction) / frameRate) }

    func undo() { guard let prior = undoStack.popLast() else { return }; redoStack.append(document); document = prior; updateHistoryState() }
    func redo() { guard let next = redoStack.popLast() else { return }; undoStack.append(document); document = next; updateHistoryState() }

    private func merge(id: UUID, direction: Int) {
        mutate { document in var ordered = document.orderedSegments; guard let index = ordered.firstIndex(where: { $0.id == id }) else { return }; let otherIndex = index + direction; guard ordered.indices.contains(otherIndex) else { return }; let lowerIndex = min(index, otherIndex), upperIndex = max(index, otherIndex); let first = ordered[lowerIndex], second = ordered[upperIndex]; let words = (first.timedWords + second.timedWords).enumerated().map { offset, word in TimedCaptionWord(id: word.id, startTime: word.startTime, endTime: word.endTime, text: word.text, confidence: word.confidence, order: offset) }; var merged = first; merged.endTime = max(first.endTime, second.endTime); merged.text = [first.text, second.text].filter { !$0.isEmpty }.joined(separator: " "); merged.timedWords = words; merged.source = first.source == second.source ? first.source : .manual; ordered[lowerIndex] = merged; ordered.remove(at: upperIndex); document.segments = ordered
        }
    }
    private func mutate(_ change: (inout CaptionDocument) -> Void) { let before = document; change(&document); document = normalized(document); guard document != before else { return }; for segment in document.segments where originalText[segment.id] == nil { originalText[segment.id] = segment.text }; undoStack.append(before); redoStack = []; updateHistoryState() }
    private func normalized(_ document: CaptionDocument) -> CaptionDocument { CaptionDocument(segments: document.orderedSegments.enumerated().map { index, segment in var value = segment; value.order = index; return value }) }
    private func rememberOriginalText(_ document: CaptionDocument) { originalText = Dictionary(uniqueKeysWithValues: document.segments.map { ($0.id, $0.text) }) }
    private func updateHistoryState() { canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty }
}
