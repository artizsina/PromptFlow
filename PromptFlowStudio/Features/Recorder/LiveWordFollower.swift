@preconcurrency import AVFoundation
import Foundation
import Observation
@preconcurrency import Speech

/// Passes the camera's microphone audio on to whoever is listening, from the capture queue.
final class AudioSampleTap: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((CMSampleBuffer) -> Void)?
    func setHandler(_ handler: ((CMSampleBuffer) -> Void)?) { lock.lock(); self.handler = handler; lock.unlock() }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        lock.lock(); let handler = handler; lock.unlock()
        handler?(sampleBuffer)
    }
}

/// One script word and where it sits in the script text.
struct ScriptWord: Equatable, Sendable {
    let range: Range<String.Index>
    let key: String
}

/// Listens while a take records and works out which script word you have reached,
/// so the prompter can light it up and the captions can use the moment each word was said.
@MainActor @Observable final class LiveWordFollower {
    let script: String
    let words: [ScriptWord]
    /// How many script words have been said so far; the next one is `words[spokenCount]`.
    private(set) var spokenCount = 0
    private(set) var isListening = false
    /// Seconds into the take at which each script word was said, by word index.
    @ObservationIgnored private(set) var wordTimes: [Int: Double] = [:]

    @ObservationIgnored private let current = ListenerBox()
    @ObservationIgnored private var passStartedAt = Date()
    @ObservationIgnored private var quickFailures = 0
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private weak var tap: AudioSampleTap?
    @ObservationIgnored private var startedAt = Date()
    /// Where the current recognition pass began, in words and in seconds, after a pass ends and listening restarts.
    @ObservationIgnored private var baseCount = 0
    @ObservationIgnored private var baseTime = 0.0
    @ObservationIgnored private var generation = 0

    init(script: String) {
        self.script = script
        var found: [ScriptWord] = []
        var index = script.startIndex
        while index < script.endIndex {
            guard let start = script[index...].firstIndex(where: { !$0.isWhitespace }) else { break }
            let end = script[start...].firstIndex(where: \.isWhitespace) ?? script.endIndex
            let key = Self.key(String(script[start..<end]))
            if !key.isEmpty { found.append(ScriptWord(range: start..<end, key: key)) }
            index = end
        }
        words = found
    }

    static func key(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Starts listening. With a tap, the audio comes from the camera recording; without one, straight from the microphone.
    func start(tap: AudioSampleTap?) {
        guard !words.isEmpty, SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        stop()
        spokenCount = 0; wordTimes = [:]; baseCount = 0; baseTime = 0; startedAt = .now
        self.tap = tap
        isListening = true; quickFailures = 0
        let current = current
        tap?.setHandler { buffer in current.append(buffer) }
        if tap == nil { startEngine() }
        beginPass()
    }

    func stop() {
        guard isListening || current.listener != nil else { return }
        isListening = false
        generation += 1
        tap?.setHandler(nil)
        engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil
        current.listener?.finish(); current.listener = nil
    }

    /// The words said, as timed caption words for lining the script up with the take.
    func timedWords() -> [TimedCaptionWord] {
        let said = wordTimes.keys.sorted()
        return said.enumerated().map { order, index in
            let start = wordTimes[index] ?? 0
            let next = order + 1 < said.count ? (wordTimes[said[order + 1]] ?? start + 0.4) : start + 0.45
            return TimedCaptionWord(startTime: start, endTime: max(start + 0.12, min(next, start + 1.2)), text: String(script[words[index].range]), order: order)
        }
    }

    private func beginPass() {
        generation += 1
        let pass = generation
        let contextual = Array(Set(words.map { String(script[$0.range]) })).prefix(100)
        guard let listener = SpeechListener(contextualStrings: Array(contextual), onResult: { [weak self] segments, ended in
            Task { @MainActor in self?.handle(segments, ended: ended, pass: pass) }
        }) else { isListening = false; return }
        passStartedAt = .now
        current.listener = listener
    }

    private func startEngine() {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { return }
        let current = current
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in current.append(buffer) }
        do { try engine.start(); self.engine = engine } catch { input.removeTap(onBus: 0) }
    }

    private func handle(_ segments: [SpeechListener.Segment], ended: Bool, pass: Int) {
        guard pass == generation, isListening else { return }
        let now = Date.now.timeIntervalSince(startedAt)
        var position = baseCount
        var previousKey = ""
        for segment in segments {
            let key = Self.key(segment.text)
            defer { if !key.isEmpty { previousKey = key } }
            guard !key.isEmpty, position < words.count else { continue }
            let window = position..<min(words.count, position + 8)
            // After going off the script, or skipping part of it, two words in a row that match the script further on
            // pick up from there, so highlighting carries on instead of waiting at the old place.
            guard let match = window.first(where: { Self.matches(words[$0].key, key) })
                    ?? Self.rejoin(words, from: window.upperBound, previous: previousKey, current: key) else { continue }
            let time = segment.timestamp > 0 ? baseTime + segment.timestamp : max(0, now - 0.35)
            for skipped in position..<match where wordTimes[skipped] == nil { wordTimes[skipped] = time }
            if wordTimes[match] == nil { wordTimes[match] = time }
            position = match + 1
        }
        if position > spokenCount { spokenCount = position }
        // A recognition pass can end on its own (a long pause, or a time limit); keep following with a fresh one.
        if ended {
            // Stop retrying if recognition keeps failing straight away, such as when it isn't available.
            if Date.now.timeIntervalSince(passStartedAt) < 1.5 && segments.isEmpty { quickFailures += 1 } else { quickFailures = 0 }
            baseCount = spokenCount; baseTime = now
            current.listener?.finish(); current.listener = nil
            if quickFailures < 3 { beginPass() } else { isListening = false }
        }
    }

    /// The first place after `start` where the script has `previous` then `current`, both exact and not both tiny words.
    static func rejoin(_ words: [ScriptWord], from start: Int, previous: String, current: String) -> Int? {
        guard !previous.isEmpty, previous.count + current.count >= 6, start < words.count else { return nil }
        return (max(start, 1)..<words.count).first { words[$0].key == current && words[$0 - 1].key == previous }
    }

    /// Close enough to count as the same word: equal, or one letter off in a longer word.
    static func matches(_ expected: String, _ heard: String) -> Bool {
        if expected == heard { return true }
        guard expected.count >= 4, heard.count >= 4 else { return false }
        if expected.hasPrefix(heard) || heard.hasPrefix(expected) { return true }
        let a = Array(expected), b = Array(heard)
        guard abs(a.count - b.count) <= 1 else { return false }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count { current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)) }
            previous = current
        }
        return previous[b.count] <= 1
    }
}

/// One speech recognition pass. Everything here runs off the main actor, where Speech calls back.
final class SpeechListener: @unchecked Sendable {
    struct Segment: Sendable { let text: String; let timestamp: Double }
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?

    init?(contextualStrings: [String], onResult: @escaping @Sendable ([Segment], Bool) -> Void) {
        // On the device only: audio heard while recording is never sent anywhere. Without offline recognition there is simply no highlighting.
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { return nil }
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = contextualStrings
        request.requiresOnDeviceRecognition = true
        task = recognizer.recognitionTask(with: request) { result, error in
            if let result {
                let segments = result.bestTranscription.segments.map { Segment(text: $0.substring, timestamp: $0.timestamp) }
                onResult(segments, result.isFinal)
            } else if error != nil {
                onResult([], true)
            }
        }
    }

    func append(_ buffer: CMSampleBuffer) { request.appendAudioSampleBuffer(buffer) }
    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }
    func finish() { request.endAudio(); task?.cancel(); task = nil }
}

/// The recognition pass that audio goes to right now, reachable from the audio threads.
final class ListenerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: SpeechListener?
    var listener: SpeechListener? {
        get { lock.lock(); defer { lock.unlock() }; return value }
        set { lock.lock(); value = newValue; lock.unlock() }
    }
    func append(_ buffer: CMSampleBuffer) { listener?.append(buffer) }
    func append(_ buffer: AVAudioPCMBuffer) { listener?.append(buffer) }
}
