import AVFoundation
import SwiftUI

/// Shown right after a video take: it plays straight away with its captions on, in the style you use,
/// and you can switch styles, save it with captions, or go on to edit them.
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
        GeometryReader { geometry in
            VStack(spacing: 14) {
                header
                CaptionVideoStage(playback: playback, document: hasCaptions && showsCaptions ? document : CaptionDocument(), preset: shownPreset, aspectRatio: aspect, maxHeight: max(240, geometry.size.height - 330))
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                captionControls
                Spacer(minLength: 0)
                actions
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 12)
        }
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(white: 0.11), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .onAppear {
            if let saved = CaptionPreset.builtIns.first(where: { $0.name == captionStyleName }) { preset = saved }
            playback.load(ImportedMedia(url: url, duration: session.duration, hasAudio: true))
            playback.setEffects(effects)
            playback.play()
            Task { if let shape = await Self.aspectRatio(of: url) { aspect = shape } }
        }
        .onDisappear { playback.pause() }
        .onChange(of: preset.name) { _, name in captionStyleName = name }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your Take").font(.title2.bold())
                Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Button(action: done) { Text("Done").font(.body.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 8) }
                .buttonStyle(.plain).background(.white.opacity(0.14), in: Capsule())
                .keyboardShortcut(.cancelAction)
        }
    }

    private var subtitle: String {
        let length = CaptionTime.format(session.duration)
        return hasCaptions ? "\(length) · Captions ready" : length
    }

    @ViewBuilder private var captionControls: some View {
        if hasCaptions {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Captions").font(.headline)
                    Spacer()
                    Toggle("Show captions", isOn: $showsCaptions).labelsHidden().tint(.accentColor)
                }
                if showsCaptions { CaptionStyleStrip(preset: $preset).environment(\.colorScheme, .dark) }
            }
            .padding(12)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            Label("This take has no script to make captions from. Tap Edit Captions to make them from your voice.", systemImage: "captions.bubble")
                .font(.callout).foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 10) {
            if hasCaptions && showsCaptions {
                CaptionedVideoBar(videoURL: url, document: document, preset: shownPreset, effects: effects)
            } else {
                VideoSaveBar(url: url)
            }
            HStack(spacing: 10) {
                Button(action: editCaptions) { Label("Edit Captions", systemImage: "pencil").frame(maxWidth: .infinity, minHeight: 36) }
                    .buttonStyle(.bordered)
                ShareLink(item: url) { Label("Original", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 36) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Share the video without captions")
            }
            .tint(.white)
        }
    }

    private static func aspectRatio(of url: URL) async -> CGFloat? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let shown = size.applying(transform)
        return abs(shown.height) > 0 ? abs(shown.width) / abs(shown.height) : nil
    }
}
