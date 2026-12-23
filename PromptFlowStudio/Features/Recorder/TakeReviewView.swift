import AVFoundation
import SwiftUI

/// Shown right after a video take. The take plays big and on a loop with its captions on, in your style.
/// Pick another style, or Off, from the row of styles, then Save Video saves exactly what you see.
struct TakeReviewView: View {
    let session: RecordingSession
    let url: URL
    let done: () -> Void
    let editCaptions: () -> Void
    private enum SaveState: Equatable { case ready, working(String), saved, failed(String) }
    @State private var playback = MediaPlaybackController()
    @State private var preset = CaptionPreset.builtIns.first ?? CaptionPreset(name: "One Word")
    @State private var showsCaptions = true
    @State private var aspect: CGFloat = 9.0 / 16.0
    @State private var saveState: SaveState = .ready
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
            stage.layoutPriority(1)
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
        .onChange(of: preset.name) { _, name in captionStyleName = name; resetSave() }
        .onChange(of: showsCaptions) { resetSave() }
    }

    /// The video as big as the screen allows, with its captions drawn where they will be saved.
    private var stage: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    ZStack {
                        LoopingPlayerView(player: playback.player)
                        if captionsOn {
                            CaptionPreviewView(document: document, preset: shownPreset, playhead: playback.currentTime, overVideo: true, scale: geometry.size.width / CaptionBurnInService.referenceWidth)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { playback.togglePlayback() }
            .overlay { if !playback.isPlaying { Image(systemName: "play.fill").font(.system(size: 46)).foregroundStyle(.white.opacity(0.9)).shadow(radius: 8).allowsHitTesting(false) } }
            .overlay(alignment: .topLeading) {
                Button(action: done) { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 38, height: 38) }
                    .buttonStyle(.plain).background(.black.opacity(0.45), in: Circle()).padding(12)
                    .accessibilityLabel("Close").keyboardShortcut(.cancelAction)
            }
            .overlay(alignment: .topTrailing) {
                Text(CaptionTime.format(session.duration)).font(.footnote.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule()).padding(14)
            }
            .frame(maxWidth: .infinity)
    }

    private var bottomRow: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button(action: editCaptions) { Label("Edit", systemImage: "pencil").font(.body.weight(.semibold)).frame(minWidth: 96, minHeight: 50) }
                    .buttonStyle(.plain).background(.white.opacity(0.14), in: Capsule())
                Button(action: save) {
                    HStack(spacing: 8) {
                        if case .working = saveState { ProgressView().tint(.black) } else { Image(systemName: saveState == .saved ? "checkmark" : "arrow.down.to.line") }
                        Text(saveTitle)
                    }
                    .font(.body.weight(.bold)).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.plain).foregroundStyle(.black).background(.white, in: Capsule())
                .disabled(saveState != .ready && !isFailed)
            }
            if case let .failed(message) = saveState { Label(message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(StudioTheme.warning) }
        }
    }

    private var isFailed: Bool { if case .failed = saveState { true } else { false } }
    private var saveTitle: String {
        switch saveState {
        case .ready, .failed: "Save Video"
        case let .working(step): step
        case .saved: "Saved to Photos"
        }
    }

    private func resetSave() { if saveState == .saved || isFailed { saveState = .ready } }

    /// Saves what is on screen: with the captions in the chosen style, or without when they are off.
    private func save() {
        Task {
            do {
                var file = url
                var made: URL?
                if captionsOn || !effects.isEmpty {
                    saveState = .working(captionsOn ? "Adding captions…" : "Preparing…")
                    file = try await CaptionBurnInService().export(videoURL: url, document: captionsOn ? document : CaptionDocument(), preset: shownPreset, effects: effects)
                    made = file
                }
                saveState = .working("Saving…")
                try await VideoLibrarySaver().save(file)
                if let made { try? FileManager.default.removeItem(at: made) }
                saveState = .saved
            } catch { saveState = .failed(error.localizedDescription) }
        }
    }

    private static func aspectRatio(of url: URL) async -> CGFloat? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let shown = size.applying(transform)
        return abs(shown.height) > 0 ? abs(shown.width) / abs(shown.height) : nil
    }
}

/// A thin bar showing where the take is; drag it to move through the take.
private struct ScrubBar: View {
    let playback: MediaPlaybackController
    var body: some View {
        GeometryReader { geometry in
            let progress = playback.duration > 0 ? min(1, playback.currentTime / playback.duration) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(.white).frame(width: max(4, geometry.size.width * progress))
            }
            .frame(height: 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                playback.seek(to: max(0, min(1, value.location.x / geometry.size.width)) * playback.duration)
            })
        }
        .frame(height: 22)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(CaptionTime.format(playback.currentTime)) of \(CaptionTime.format(playback.duration))")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 2.0 : -2.0
            playback.seek(to: playback.currentTime + step)
        }
    }
}

/// Off, then every caption style, each name drawn in its own look.
private struct StyleRow: View {
    @Binding var preset: CaptionPreset
    @Binding var showsCaptions: Bool
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(selected: !showsCaptions, id: "Off") { showsCaptions = false } label: {
                        Text("Off").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                    ForEach(CaptionPreset.builtIns) { style in
                        chip(selected: showsCaptions && style.name == preset.name, id: style.name) { preset = style; showsCaptions = true } label: { StyleName(style: style) }
                    }
                }
                .padding(.vertical, 2)
            }
            .onAppear { reader.scrollTo(showsCaptions ? preset.name : "Off", anchor: .center) }
        }
    }

    private func chip(selected: Bool, id: String, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) { label().padding(.horizontal, 14).frame(height: 40) }
            .buttonStyle(.plain)
            .background(.white.opacity(selected ? 0.2 : 0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.9 : 0), lineWidth: 2))
            .accessibilityLabel(id == "Off" ? "Captions off" : id)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .id(id)
    }
}

/// A style's name in that style's font, case and colors.
private struct StyleName: View {
    let style: CaptionPreset
    var body: some View {
        let name = switch style.capitalization { case .uppercase: style.name.uppercased(); case .lowercase: style.name.lowercased(); case .original: style.name }
        let highlight = Color(red: style.highlightColor.red, green: style.highlightColor.green, blue: style.highlightColor.blue)
        let text = Text(name).font(.system(size: 15, weight: weight, design: style.fontFamily == "System Serif" ? .serif : .rounded))
        switch style.effect {
        case .box:
            text.foregroundStyle(CaptionPreviewView.readableText(on: style.highlightColor)).padding(.horizontal, 6).padding(.vertical, 2).background(highlight, in: RoundedRectangle(cornerRadius: 6))
        case .glow:
            text.foregroundStyle(.white).shadow(color: highlight, radius: 4).shadow(color: highlight, radius: 8)
        case .underline:
            text.foregroundStyle(.white).overlay(alignment: .bottom) { Capsule().fill(highlight).frame(height: 3).offset(y: 3) }
        default:
            text.foregroundStyle(highlight).shadow(color: .black, radius: 0, x: 1, y: 1)
        }
    }
    private var weight: Font.Weight { switch style.fontWeight { case .regular: .regular; case .medium: .medium; case .semibold: .semibold; case .bold: .bold; case .heavy: .heavy } }
}
