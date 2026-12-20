import Foundation
import Observation
import Speech

enum SpeechTranscriptionError: Error, Equatable, LocalizedError {
    case permissionDenied, restricted, recognizerUnavailable, unsupportedLanguage, noAudio, cancelled, recognitionFailed(String)
    var errorDescription: String? { switch self { case .permissionDenied: "Speech recognition permission was denied."; case .restricted: "Speech recognition is restricted on this device."; case .recognizerUnavailable: "Speech recognition is currently unavailable. An on-device model or network connection may be required."; case .unsupportedLanguage: "The selected language is not supported."; case .noAudio: "This video does not contain an audio track."; case .cancelled: "Transcription was cancelled."; case let .recognitionFailed(message): "Transcription failed: \(message)" } }
}

@MainActor @Observable final class SpeechTranscriptionService {
    private(set) var status: TranscriptionStatus = .notRequested
    private(set) var progress = 0.0
    private var recognitionTask: SFSpeechRecognitionTask?

    var supportedLocales: [Locale] { SFSpeechRecognizer.supportedLocales().sorted { $0.identifier.localizedStandardCompare($1.identifier) == .orderedAscending } }

    func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        status = .requestingPermission
        return await withCheckedContinuation { continuation in SFSpeechRecognizer.requestAuthorization { value in continuation.resume(returning: value) } }
    }

    func transcribeAudio(at url: URL, locale: Locale) async throws -> CaptionDocument {
        let authorization = SFSpeechRecognizer.authorizationStatus()
        guard authorization == .authorized else { status = authorization == .restricted ? .unavailable : .permissionDenied; throw authorization == .restricted ? SpeechTranscriptionError.restricted : SpeechTranscriptionError.permissionDenied }
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { status = .unavailable; throw SpeechTranscriptionError.unsupportedLanguage }
        guard recognizer.isAvailable else { status = .unavailable; throw SpeechTranscriptionError.recognizerUnavailable }
        status = .transcribing; progress = 0
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = true
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                var finished = false
                recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    Task { @MainActor in
                        guard !finished else { return }
                        if let error { finished = true; self?.status = .failed; continuation.resume(throwing: SpeechTranscriptionError.recognitionFailed(error.localizedDescription)); return }
                        guard let result else { return }
                        self?.progress = result.isFinal ? 1 : min(0.95, (self?.progress ?? 0) + 0.05)
                        if result.isFinal { finished = true; self?.status = .completed; continuation.resume(returning: Self.document(from: result.bestTranscription)) }
                    }
                }
            }
        } onCancel: { Task { @MainActor [weak self] in self?.cancel() } }
    }

    func cancel() { recognitionTask?.cancel(); recognitionTask = nil; status = .cancelled }

    private static func document(from transcription: SFTranscription) -> CaptionDocument {
        let words = transcription.segments.enumerated().map { index, value in TimedCaptionWord(startTime: value.timestamp, endTime: value.timestamp + value.duration, text: value.substring, confidence: Double(value.confidence), order: index) }
        guard let first = words.first, let last = words.last else { return CaptionDocument() }
        return CaptionDocument(segments: [CaptionSegment(startTime: first.startTime, endTime: last.endTime, text: transcription.formattedString, order: 0, timedWords: words)])
    }
}
