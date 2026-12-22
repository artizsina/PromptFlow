import Foundation
import Observation
import Speech

enum SpeechTranscriptionError: Error, Equatable, LocalizedError {
    case permissionDenied, restricted, recognizerUnavailable, unsupportedLanguage, noAudio, cancelled, recognitionFailed(String)
    var errorDescription: String? { switch self { case .permissionDenied: "Speech recognition permission was denied."; case .restricted: "Speech recognition is restricted on this device."; case .recognizerUnavailable: "Speech recognition is currently unavailable. An on-device model or network connection may be required."; case .unsupportedLanguage: "The selected language is not supported."; case .noAudio: "This video does not contain an audio track."; case .cancelled: "Transcription was cancelled."; case let .recognitionFailed(message): "Transcription failed: \(message)" } }
}

@MainActor private final class FinishFlag { var value = false }

@MainActor @Observable final class SpeechTranscriptionService {
    private(set) var status: TranscriptionStatus = .notRequested
    private(set) var progress = 0.0
    private var recognitionTask: SFSpeechRecognitionTask?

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

    func transcribeAudio(at url: URL, locale: Locale) async throws -> CaptionDocument {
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
                // The handler runs on a background queue, so it is @Sendable and hands only plain values to the main actor.
                recognitionTask = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
                    let message = error?.localizedDescription
                    let isFinal = result?.isFinal ?? false
                    let document = isFinal ? result.map { Self.document(from: $0.bestTranscription) } : nil
                    let hasResult = result != nil
                    Task { @MainActor in
                        guard !finished.value else { return }
                        if let message { finished.value = true; self?.status = .failed; continuation.resume(throwing: SpeechTranscriptionError.recognitionFailed(message)); return }
                        guard hasResult else { return }
                        self?.progress = isFinal ? 1 : min(0.95, (self?.progress ?? 0) + 0.05)
                        if let document { finished.value = true; self?.status = .completed; continuation.resume(returning: document) }
                    }
                }
            }
        } onCancel: { Task { @MainActor [weak self] in self?.cancel() } }
    }

    /// True when this language can only be recognized by sending audio to Apple.
    func needsServer(for identifier: String) -> Bool {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)) else { return false }
        return !recognizer.supportsOnDeviceRecognition
    }

    func cancel() { recognitionTask?.cancel(); recognitionTask = nil; status = .cancelled }

    private nonisolated static func document(from transcription: SFTranscription) -> CaptionDocument {
        let words = transcription.segments.enumerated().map { index, value in TimedCaptionWord(startTime: value.timestamp, endTime: value.timestamp + value.duration, text: value.substring, confidence: Double(value.confidence), order: index) }
        guard let first = words.first, let last = words.last else { return CaptionDocument() }
        return CaptionDocument(segments: [CaptionSegment(startTime: first.startTime, endTime: last.endTime, text: transcription.formattedString, order: 0, timedWords: words)])
    }
}
