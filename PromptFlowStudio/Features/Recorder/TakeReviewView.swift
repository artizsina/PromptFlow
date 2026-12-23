import AVFoundation
import SwiftUI

/// Shown right after a video take. The take plays big and on a loop with its captions on, in your style.
/// Pick another style, or Off, from the row of styles, then Save Video saves exactly what you see.
struct TakeReviewView: View {
    let session: RecordingSession
    let url: URL
    let done: () -> Void
    let editCaptions: () -> Void
    @State private var playback = MediaPlaybackController()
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
            if hasCaptions { StyleRow(preset: $preset, showsCaptions: $showsCaptions) }
            else { Text("No script on this take, so no captions yet. Tap Edit to make them from your voice.").font(.footnote).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading) }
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
        }
        .onDisappear { playback.pause() }
        .onChange(of: preset.name) { _, name in captionStyleName = name }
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
