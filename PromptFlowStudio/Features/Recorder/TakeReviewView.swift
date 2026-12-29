import AVFoundation
import SwiftData
import SwiftUI

/// Shown right after a video take. The take plays big and on a loop with its captions on, in your style.
/// Pick another style, or Off, from the row of styles, then Save Video saves exactly what you see.
/// Every take is listened to straight away, so its captions show what you actually said, word by word.
/// With a script, the script's captions show first and are swapped for what you said once it is heard.
struct TakeReviewView: View {
    let session: RecordingSession
    let url: URL
    let done: () -> Void
    let editCaptions: () -> Void
    @State private var playback = MediaPlaybackController()
    @Environment(\.modelContext) private var context
    @State private var speech = SpeechTranscriptionService()
    @State private var voice: VoiceState = .idle
    private enum VoiceState: Equatable { case idle, listening, askFirst, nothingHeard, failed(String), done }
    @State private var preset = CaptionPreset.builtIns.first ?? CaptionPreset(name: "One Word")
    @State private var showsCaptions = true
    @State private var aspect: CGFloat = 9.0 / 16.0
    @AppStorage("captionStyleName") private var captionStyleName = CaptionPreset.builtIns.first?.name ?? ""
    @AppStorage("captionSize") private var captionSize = 1.0

    private var document: CaptionDocument { session.captionTrack?.document ?? CaptionDocument() }
    private var hasCaptions: Bool { !document.segments.isEmpty }
    private var captionsOn: Bool { hasCaptions && showsCaptions }
    private var effects: VideoEffects { session.videoEffects }
    /// The chosen style at the chosen size, as on the Captions screen.
    private var shownPreset: CaptionPreset {
        var style = preset
        style.fontSize = preset.fontSize * captionSize
        if effects.keysToGreen && style.highlightColor.isGreenish { style.highlightColor = .yellow }
        if effects.keysToGreen && style.textColor.isGreenish { style.textColor = .white }
        return style
    }

    var body: some View {
        VStack(spacing: 12) {
            TakeStage(playback: playback, document: captionsOn ? document : CaptionDocument(), preset: shownPreset, aspect: aspect) {
                Button(action: done) { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 38, height: 38) }
                    .buttonStyle(.plain).background(.black.opacity(0.45), in: Circle())
                    .accessibilityLabel("Close").keyboardShortcut(.cancelAction)
            } trailing: {
                Text(CaptionTime.format(session.duration)).font(.footnote.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule())
            }
            .layoutPriority(1)
            ScrubBar(playback: playback).padding(.horizontal, 6)
            if hasCaptions {
                StyleRow(preset: $preset, showsCaptions: $showsCaptions)
                // With the script's captions showing, only listening and the question about Apple are shown; a failure keeps them quietly.
                if voice == .listening || voice == .askFirst { voiceStatus }
            } else { voiceStatus }
            bottomRow
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            if let saved = CaptionPreset.builtIns.first(where: { $0.name == captionStyleName }) { preset = saved }
            playback.loops = true
            playback.load(ImportedMedia(url: url, duration: session.duration, hasAudio: true))
            playback.setEffects(effects)
            playback.play()
            Task { if let shape = await Self.aspectRatio(of: url) { aspect = shape } }
            Task { await listenToTake() }
        }
        .onDisappear { playback.pause(); if voice == .listening { speech.cancel() } }
        .onChange(of: preset.name) { _, name in captionStyleName = name }
    }

    /// While there are no captions: listening, a question before audio leaves the phone, or what went wrong.
    @ViewBuilder private var voiceStatus: some View {
        Group {
            switch voice {
            case .listening:
                HStack(spacing: 10) { ProgressView().tint(.white); Text(hasScript ? "Listening to your take so the captions match what you said…" : "Listening to your take to write your captions…") }
            case .askFirst:
                VStack(alignment: .leading, spacing: 8) {
                    Text(hasScript ? "Said something different from the script? This language is recognized by Apple's speech service, so your take's audio is sent to Apple to match the captions to what you said." : "This language is recognized by Apple's speech service, so your take's audio is sent to Apple to make captions.")
                    Button("Make Captions from My Voice") { Task { await listen() } }.buttonStyle(.borderedProminent)
                }
            case .nothingHeard:
                Text("No words were heard in this take. Tap Edit to type your own captions.")
            case let .failed(message):
                VStack(alignment: .leading, spacing: 8) { Text(message); Button("Try Again") { Task { await listen() } }.buttonStyle(.bordered) }
            case .idle, .done:
                Text("No captions yet. Tap Edit to add them.")
            }
        }
        .font(.footnote).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hasScript: Bool { !session.scriptSnapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Every new take is listened to, so its captions are what you said, word by word, even where you left the script.
    /// Captions already made from your voice, or edited, are kept. When the language can't be recognized
    /// on the phone, it asks first instead, as the audio would go to Apple.
    private func listenToTake() async {
        guard voice == .idle, session.rawTranscript == nil, !hasCaptions || isScriptTrack else { return }
        if await speech.sendsAudioToApple(for: Locale.current) { voice = .askFirst } else { await listen() }
    }

    /// Captions still as made from the script when recording stopped, not yet from your voice or edited.
    private var isScriptTrack: Bool {
        guard let track = session.captionTrack else { return false }
        return track.source == .prompterScript || track.source == .alignedPrompterScript
    }

    private func listen() async {
        voice = .listening
        session.transcriptionStatus = .transcribing
        do {
            let made = try await speech.voiceCaptions(for: url, locale: Locale.current, settings: CaptionSegmentationSettings(), script: session.scriptSnapshot)
            session.rawTranscript = made.heard
            session.transcriptionStatus = .completed
            // Nothing heard keeps the script's captions, if there are any.
            if made.captions.segments.isEmpty { voice = .nothingHeard }
            else {
                session.captionTrack = CaptionTrack(videoID: session.id, source: .speechRecognition, document: made.captions, languageCode: Locale.current.identifier)
                session.captionSource = .speechRecognition
                voice = .done
            }
        } catch SpeechTranscriptionError.cancelled {
            session.transcriptionStatus = .cancelled; voice = .idle
        } catch MediaImportError.noAudioTrack {
            session.transcriptionStatus = .failed; voice = .nothingHeard
        } catch {
            session.transcriptionStatus = .failed; voice = .failed(error.localizedDescription)
        }
        try? context.save()
    }

    private var bottomRow: some View {
        HStack(spacing: 10) {
            Button(action: editCaptions) { Label("Edit", systemImage: "pencil").font(.body.weight(.semibold)).frame(minWidth: 96, minHeight: 50) }
                .buttonStyle(.plain).background(.white.opacity(0.14), in: Capsule())
            SaveVideoButton(url: url, document: captionsOn ? document : CaptionDocument(), preset: shownPreset, effects: effects)
        }
    }

    private static func aspectRatio(of url: URL) async -> CGFloat? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let shown = size.applying(transform)
        return abs(shown.height) > 0 ? abs(shown.width) / abs(shown.height) : nil
    }
}
