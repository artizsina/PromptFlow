import AVFoundation
import SwiftUI

/// The take as big as the space allows, looping, with its captions drawn where they will be saved.
/// Tap to pause. Small controls sit in its top corners.
struct TakeStage<Leading: View, Trailing: View>: View {
    let playback: MediaPlaybackController
    let document: CaptionDocument
    let preset: CaptionPreset
    let aspect: CGFloat
    var isVoice = false
    /// Called when the caption on the video is tapped; without it a tap anywhere plays or pauses.
    var onCaptionTap: (() -> Void)? = nil
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    ZStack {
                        LoopingPlayerView(player: playback.player)
                        if isVoice { Image(systemName: "waveform").font(.system(size: 64, weight: .light)).foregroundStyle(.white.opacity(0.35)) }
                        CaptionPreviewView(document: document, preset: preset, playhead: playback.currentTime, overVideo: true, scale: geometry.size.width / CaptionBurnInService.referenceWidth, onTap: onCaptionTap)
                        if !isVoice { WatermarkBadge(size: geometry.size) }
                    }
                    .background(Color(white: 0.08))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { playback.togglePlayback() }
            .overlay { if !playback.isPlaying { Image(systemName: "play.fill").font(.system(size: 46)).foregroundStyle(.white.opacity(0.9)).shadow(radius: 8).allowsHitTesting(false) } }
            .overlay(alignment: .topLeading) { leading.padding(12) }
            .overlay(alignment: .bottomTrailing) { trailing.padding(12) }
            .frame(maxWidth: .infinity)
            .accessibilityAction(named: playback.isPlaying ? "Pause" : "Play") { playback.togglePlayback() }
    }
}

/// The watermark on the preview, where it will be in the saved video, for free users. While Premium is sold, tapping it shows Premium.
private struct WatermarkBadge: View {
    let size: CGSize
    @Environment(AppEnvironment.self) private var environment
    @State private var showingPremium = false
    var body: some View {
        if !environment.premium.isPremium {
            let scale = size.width / CaptionBurnInService.referenceWidth
            Group {
                if PremiumStore.isOffered {
                    Button { showingPremium = true } label: { Watermark(scale: scale) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows Premium, which removes it")
                        .sheet(isPresented: $showingPremium) { PremiumView() }
                } else {
                    // Only a mark: it lets taps through to the video, as nothing can be bought yet.
                    Watermark(scale: scale).allowsHitTesting(false)
                }
            }
            .padding(.bottom, 14 * scale).padding(.trailing, 12 * scale)
            .frame(width: size.width, height: size.height, alignment: .bottomTrailing)
            .accessibilityLabel("Made with SelfiePrompt watermark")
        }
    }
}

/// The big white Save Video button: saves what is on screen, captions and look included, to Photos.
struct SaveVideoButton: View {
    private enum SaveState: Equatable { case ready, working(String), saved, failed(String) }
    let url: URL
    let document: CaptionDocument
    let preset: CaptionPreset
    let effects: VideoEffects
    /// A small "Save" capsule for a top bar; a problem shows in an alert instead of under the button.
    var compact = false
    @Environment(AppEnvironment.self) private var environment
    @State private var state: SaveState = .ready

    var body: some View {
        if compact { compactButton } else { fullButton }
    }

    private var compactButton: some View {
        Button(action: save) {
            HStack(spacing: 6) {
                if case .working = state { ProgressView().tint(.black).controlSize(.small) } else if state == .saved { Image(systemName: "checkmark") }
                Text(compactTitle)
            }
            .font(.subheadline.weight(.bold)).padding(.horizontal, 16).frame(minWidth: 72, minHeight: 36)
        }
        .buttonStyle(.plain).foregroundStyle(.black).background(.white, in: Capsule())
        .disabled(isBusy || state == .saved)
        .accessibilityLabel(title)
        .alert("The video could not be saved", isPresented: Binding(get: { if case .failed = state { true } else { false } }, set: { if !$0 { state = .ready } })) {
            Button("OK", role: .cancel) { state = .ready }
        } message: { if case let .failed(message) = state { Text(message) } }
        .onChange(of: document) { reset() }
        .onChange(of: preset) { reset() }
        .onChange(of: effects) { reset() }
    }

    private var compactTitle: String {
        switch state {
        case .ready, .failed: "Save"
        case .working: "Saving"
        case .saved: "Saved"
        }
    }

    private var fullButton: some View {
        VStack(spacing: 6) {
            Button(action: save) {
                HStack(spacing: 8) {
                    if case .working = state { ProgressView().tint(.black) } else { Image(systemName: state == .saved ? "checkmark" : "arrow.down.to.line") }
                    Text(title)
                }
                .font(.body.weight(.bold)).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.plain).foregroundStyle(.black).background(.white, in: Capsule())
            .disabled(isBusy || state == .saved)
            if case let .failed(message) = state { Label(message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(StudioTheme.warning) }
        }
        .onChange(of: document) { reset() }
        .onChange(of: preset) { reset() }
        .onChange(of: effects) { reset() }
    }

    private var isBusy: Bool { if case .working = state { true } else { false } }
    private var title: String {
        switch state {
        case .ready, .failed: "Save Video"
        case let .working(step): step
        case .saved: "Saved to Photos"
        }
    }
    private func reset() { if !isBusy { state = .ready } }

    private func save() {
        let hasCaptions = !document.segments.isEmpty
        let watermark = !environment.premium.isPremium
        Task {
            do {
                var file = url
                var made: URL?
                if hasCaptions || !effects.isEmpty || watermark {
                    state = .working(hasCaptions ? "Adding captions…" : "Preparing…")
                    file = try await CaptionBurnInService().export(videoURL: url, document: document, preset: preset, effects: effects, watermark: watermark)
                    made = file
                }
                state = .working("Saving…")
                try await VideoLibrarySaver().save(file)
                if let made { try? FileManager.default.removeItem(at: made) }
                state = .saved
            } catch { state = .failed(error.localizedDescription) }
        }
    }
}

/// A thin bar showing where the take is; drag it to move through the take.
struct ScrubBar: View {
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
struct StyleRow: View {
    @Binding var preset: CaptionPreset
    @Binding var showsCaptions: Bool
    var includesOff = true
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if includesOff {
                        chip(selected: !showsCaptions, id: "Off") { showsCaptions = false } label: {
                            Text("Off").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                        }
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
struct StyleName: View {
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
