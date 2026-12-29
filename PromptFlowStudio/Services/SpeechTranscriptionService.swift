import AVFoundation
import Foundation
import Observation
import Speech

enum SpeechTranscriptionError: Error, Equatable, LocalizedError {
    case permissionDenied, restricted, recognizerUnavailable, unsupportedLanguage, noAudio, cancelled, recognitionFailed(String)
    var errorDescription: String? { switch self { case .permissionDenied: "Speech recognition permission was denied."; case .restricted: "Speech recognition is restricted on this device."; case .recognizerUnavailable: "Speech recognition is currently unavailable. An on-device model or network connection may be required."; case .unsupportedLanguage: "The selected language is not supported."; case .noAudio: "This video does not contain an audio track."; case .cancelled: "Transcription was cancelled."; case let .recognitionFailed(message): "Transcription failed: \(message)" } }
}

@MainActor private final class FinishFlag { var value = false }
@MainActor private final class HeardWords { var words = TranscriptAccumulator() }

/// The speech recognizer starts its transcription over after a pause, so a long take arrives in pieces,
/// and its last result holds only the last piece. This keeps every piece, in order.
struct TranscriptAccumulator: Sendable {
    private var finished: [TimedCaptionWord] = []
    private var current: [TimedCaptionWord] = []

    var all: [TimedCaptionWord] { (finished + current).enumerated().map { index, word in var value = word; value.order = index; return value } }

    mutating func add(_ words: [TimedCaptionWord]) {
        guard !words.isEmpty else { return }
        if startsOver(words) { finished += current }
        current = words
    }

    /// True when the new words are a new piece of speech instead of a longer or corrected copy of the current one.
    private func startsOver(_ words: [TimedCaptionWord]) -> Bool {
        guard let previousFirst = current.first, let previousLast = current.last, let first = words.first else { return false }
        // Timed words that begin after the current piece ended are new speech.
        if first.startTime > 0, first.startTime >= previousLast.endTime - 0.05 { return true }
        // Much shorter, and not beginning with the same word: the recognizer started again.
        return words.count < max(2, current.count / 2) && first.text.lowercased() != previousFirst.text.lowercased()
    }
}

@MainActor @Observable final class SpeechTranscriptionService {
    private(set) var status: TranscriptionStatus = .notRequested
    private(set) var progress = 0.0
    private var recognitionTask: SFSpeechRecognitionTask?
    /// Languages Apple's newer on-device speech model can write down (iOS 26 and later), as identifiers like en_US.
    private var analyzerLanguages: Set<String> = []

    init() {
        if #available(iOS 26, macOS 26, *) {
            Task { [weak self] in
                let identifiers = Set(await SpeechTranscriber.supportedLocales.map { Self.key($0) })
                self?.analyzerLanguages = identifiers
            }
        }
    }

    private nonisolated static func key(_ locale: Locale) -> String { locale.identifier(.bcp47).lowercased() }

    var supportedLocales: [Locale] { SFSpeechRecognizer.supportedLocales().sorted { $0.identifier.localizedStandardCompare($1.identifier) == .orderedAscending } }

    func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        status = .requestingPermission
        return await Self.askForAuthorization()
    }

    /// Speech calls back on a background queue. Asking from a nonisolated function keeps the callback off the main actor,
    /// where Swift 6 would stop the app for running main-actor code on the wrong thread.
    private nonisolated static func askForAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in SFSpeechRecognizer.requestAuthorization { value in continuation.resume(returning: value) } }
    }

    /// Writes down every word said in the audio file, each with its time.
    /// On iOS 26 and later this uses Apple's on-device model made for long recordings, which hears the whole take,
    /// pauses included. Older systems, and languages that model doesn't know, use the speech recognizer below.
    func transcribeAudio(at url: URL, locale: Locale) async throws -> CaptionDocument {
        if #available(iOS 26, macOS 26, *), let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return try await analyze(url: url, locale: supported)
        }
        return try await recognize(url: url, locale: locale)
    }

    @available(iOS 26, macOS 26, *)
    private func analyze(url: URL, locale: Locale) async throws -> CaptionDocument {
        status = .transcribing; progress = 0
        do {
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
            // The language model is downloaded from Apple once, if it is not on the device yet. The audio itself never leaves it.
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) { try await request.downloadAndInstall() }
            let file = try AVAudioFile(forReading: url)
            let total = Double(file.length) / max(1, file.processingFormat.sampleRate)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let words = try await withTaskCancellationHandler {
                async let heard: [TimedCaptionWord] = Self.collect(transcriber.results, total: total) { [weak self] value in self?.progress = value }
                try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
                return try await heard
            } onCancel: { Task { await analyzer.cancelAndFinishNow() } }
            try Task.checkCancellation()
            progress = 1; status = .completed
            return Self.document(from: words)
        } catch is CancellationError { status = .cancelled; throw SpeechTranscriptionError.cancelled }
        catch let error as SpeechTranscriptionError { status = .failed; throw error }
        catch { status = .failed; throw SpeechTranscriptionError.recognitionFailed(error.localizedDescription) }
    }

    /// Each word with its time, from the analyzer's results as they arrive.
    @available(iOS 26, macOS 26, *)
    private nonisolated static func collect(_ results: some AsyncSequence<SpeechTranscriber.Result, any Error>, total: Double, progress: @escaping @MainActor (Double) -> Void) async throws -> [TimedCaptionWord] {
        var words: [TimedCaptionWord] = []
        for try await result in results {
            for run in result.text.runs {
                guard let range = run.audioTimeRange else { continue }
                let text = String(result.text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                words.append(TimedCaptionWord(startTime: range.start.seconds, endTime: range.end.seconds, text: text, confidence: nil, order: words.count))
            }
            if total > 0, let last = words.last { let value = min(0.99, last.endTime / total); await progress(value) }
        }
        return words
    }

    /// One line holding every word; the caption maker splits it into captions.
    nonisolated static func document(from words: [TimedCaptionWord]) -> CaptionDocument {
        guard let first = words.first, let last = words.last else { return CaptionDocument() }
        let ordered = words.enumerated().map { index, word in var value = word; value.order = index; return value }
        return CaptionDocument(segments: [CaptionSegment(startTime: first.startTime, endTime: last.endTime, text: ordered.map(\.text).joined(separator: " "), order: 0, timedWords: ordered)])
    }

    private func recognize(url: URL, locale: Locale) async throws -> CaptionDocument {
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined { _ = await requestAuthorization() }
        let authorization = SFSpeechRecognizer.authorizationStatus()
        guard authorization == .authorized else { status = authorization == .restricted ? .unavailable : .permissionDenied; throw authorization == .restricted ? SpeechTranscriptionError.restricted : SpeechTranscriptionError.permissionDenied }
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { status = .unavailable; throw SpeechTranscriptionError.unsupportedLanguage }
        guard recognizer.isAvailable else { status = .unavailable; throw SpeechTranscriptionError.recognizerUnavailable }
        status = .transcribing; progress = 0
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = true
        // Keep audio on the device whenever the language allows it. The setup screen says when it does not.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let finished = FinishFlag()
                let heard = HeardWords()
                // The handler runs on a background queue, so it is @Sendable and hands only plain values to the main actor.
                recognitionTask = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
                    let message = error?.localizedDescription
                    let isFinal = result?.isFinal ?? false
                    let words = result.map { Self.words(from: $0.bestTranscription) }
                    let hasResult = result != nil
                    Task { @MainActor in
                        guard !finished.value else { return }
                        if let message { finished.value = true; self?.status = .failed; continuation.resume(throwing: SpeechTranscriptionError.recognitionFailed(message)); return }
                        guard hasResult else { return }
                        if let words { heard.words.add(words) }
                        self?.progress = isFinal ? 1 : min(0.95, (self?.progress ?? 0) + 0.05)
                        if isFinal { finished.value = true; self?.status = .completed; continuation.resume(returning: Self.document(from: heard.words.all)) }
                    }
                }
            }
        } onCancel: { Task { @MainActor [weak self] in self?.cancel() } }
    }

    /// True when this language can only be recognized by sending audio to Apple.
    func needsServer(for identifier: String) -> Bool {
        if analyzerLanguages.contains(Self.key(Locale(identifier: identifier))) { return false }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)) else { return false }
        return !recognizer.supportsOnDeviceRecognition
    }

    /// True when making captions in this language sends the audio to Apple, checked against the newer on-device model first.
    func sendsAudioToApple(for locale: Locale) async -> Bool {
        if #available(iOS 26, macOS 26, *), await SpeechTranscriber.supportedLocale(equivalentTo: locale) != nil { return false }
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { return false }
        return !recognizer.supportsOnDeviceRecognition
    }

    /// Captions for a take, from what was said in it: the words as heard, and the same words split into captions.
    /// With a script, words said from the script take its spelling; words said off the script stay as heard.
    func voiceCaptions(for videoURL: URL, locale: Locale, settings: CaptionSegmentationSettings, script: String = "") async throws -> (heard: CaptionDocument, captions: CaptionDocument) {
        let audioURL = try await MediaImportService().extractAudio(from: videoURL)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let heard = try await transcribeAudio(at: audioURL, locale: locale)
        let said = Self.document(from: TakeCaptionMaker.saidWords(heard: heard.orderedSegments.flatMap { $0.timedWords.sorted { $0.order < $1.order } }, script: script))
        return (heard, CaptionSegmentationService().segment(document: said, settings: settings, source: .autoCaption))
    }

    func cancel() { recognitionTask?.cancel(); recognitionTask = nil; status = .cancelled }

    private nonisolated static func words(from transcription: SFTranscription) -> [TimedCaptionWord] {
        transcription.segments.enumerated().map { index, value in TimedCaptionWord(startTime: value.timestamp, endTime: value.timestamp + value.duration, text: value.substring, confidence: Double(value.confidence), order: index) }
    }
}
