import AVKit
import SwiftUI

/// The take, with its captions drawn on top while it plays, exactly where they will be in the saved video.
struct CaptionVideoStage: View {
    let playback: MediaPlaybackController
    let document: CaptionDocument
    let preset: CaptionPreset
    let aspectRatio: CGFloat

    var body: some View {
        // A clear box in the video's own shape, at most 520 points tall, holds the player, so captions sit on the picture rather than on black bars.
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .frame(maxWidth: 520 * aspectRatio)
            .overlay {
                VideoPlayer(player: playback.player) {
                    GeometryReader { geometry in
                        CaptionPreviewView(document: document, preset: preset, playhead: playback.currentTime, overVideo: true, scale: geometry.size.width / CaptionBurnInService.referenceWidth)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: .infinity)
    }
}

struct CaptionPlaybackBar: View {
    let playback: MediaPlaybackController
    var body: some View {
        HStack(spacing: 12) {
            Button { playback.togglePlayback() } label: { Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44) }
                .buttonStyle(.borderless).accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
            Slider(value: Binding(get: { playback.currentTime }, set: { playback.seek(to: $0) }), in: 0...max(0.01, playback.duration)).accessibilityLabel("Position")
            Text("\(CaptionTime.format(playback.currentTime)) / \(CaptionTime.format(playback.duration))").font(StudioType.metadata).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// The ready-made styles, as chips. One tap restyles every caption.
struct CaptionStyleStrip: View {
    @Binding var preset: CaptionPreset
    var body: some View {
        ScrollViewReader { reader in ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CaptionPreset.builtIns) { style in
                    let selected = style.name == preset.name
                    Button { preset = style } label: { Text(style.name).font(.subheadline.weight(selected ? .semibold : .regular)).padding(.horizontal, 14).padding(.vertical, 8) }
                        .buttonStyle(.plain)
                        .background(selected ? Color.accentColor : StudioTheme.panel, in: Capsule())
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .id(style.name)
                }
            }
        }
        // Keeps the chosen style in view, including one picked on an earlier visit.
        .onAppear { reader.scrollTo(preset.name, anchor: .center) }
        }
    }
}

/// The color looks, as chips, and the green screen switch.
struct VideoEffectsPicker: View {
    @Binding var look: VideoLook
    @Binding var greenScreen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(VideoLook.allCases) { option in
                        let selected = option == look
                        Button { look = option } label: { Text(option.title).font(.subheadline.weight(selected ? .semibold : .regular)).padding(.horizontal, 14).padding(.vertical, 8) }
                            .buttonStyle(.plain)
                            .background(selected ? Color.accentColor : StudioTheme.panel, in: Capsule())
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            Toggle(isOn: $greenScreen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Green Screen")
                    Text("Keeps only you and the captions on solid green, ready to drop over other footage in a video editor.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// One slider that makes any style's captions smaller or bigger.
struct CaptionSizeSlider: View {
    @Binding var size: Double
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: $size, in: 0.5...1.6, step: 0.05).accessibilityLabel("Caption size").accessibilityValue("\(Int((size * 100).rounded())) percent")
            Image(systemName: "textformat.size.larger").foregroundStyle(.secondary).accessibilityHidden(true)
            Button("Reset") { size = 1 }.buttonStyle(.borderless).font(.subheadline).disabled(abs(size - 1) < 0.01)
        }
    }
}

/// Every caption as an editable line. Tap the time to jump the video there.
struct CaptionLineList: View {
    let editing: CaptionTimelineEditingService
    let currentTime: TimeInterval
    let seek: (TimeInterval) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(editing.document.orderedSegments) { segment in
                let isCurrent = segment.startTime <= currentTime && currentTime < segment.endTime
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Button(CaptionTime.format(segment.startTime)) { seek(segment.startTime) }
                        .font(StudioType.metadata.monospacedDigit()).buttonStyle(.borderless)
                        .accessibilityLabel("Play from \(CaptionTime.format(segment.startTime))")
                    TextField("Caption", text: Binding(get: { segment.text }, set: { if $0 != segment.text { editing.updateText(id: segment.id, text: $0) } }), axis: .vertical)
                        .textFieldStyle(.plain)
                }
                .padding(.vertical, 10).padding(.horizontal, 12)
                .background(isCurrent ? StudioTheme.selection : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                Divider().padding(.leading, 12)
            }
        }
    }
}

/// Makes the captioned copy of the take, then saves or shares it.
struct CaptionedVideoBar: View {
    private enum Phase: Equatable { case idle, rendering, ready(URL), saving, saved(URL), failed(String) }
    let videoURL: URL
    let document: CaptionDocument
    let preset: CaptionPreset
    var effects = VideoEffects()
    @State private var phase: Phase = .idle

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch phase {
            case .idle, .failed:
                Button(action: render) { Label("Make Video with Captions", systemImage: "captions.bubble.fill").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.borderedProminent)
            case .rendering:
                HStack { ProgressView(); Text("Adding captions to your video…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, minHeight: 36)
            case let .ready(url), let .saved(url):
                HStack(spacing: 12) {
                    Button { save(url) } label: { Label(phase == .saved(url) ? "Saved to Photos" : "Save to Photos", systemImage: phase == .saved(url) ? "checkmark" : "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: 36) }
                        .buttonStyle(.borderedProminent).disabled(phase == .saved(url))
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.bordered)
                }.lineLimit(1)
            case .saving:
                HStack { ProgressView(); Text("Saving to Photos…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity, minHeight: 36)
            }
            if case let .failed(message) = phase { Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(StudioTheme.warning) }
        }
        // Any change to the captions or style means the copy must be made again.
        .onChange(of: document) { reset() }
        .onChange(of: preset) { reset() }
        .onChange(of: effects) { reset() }
    }

    private func reset() { if case let .ready(url) = phase { try? FileManager.default.removeItem(at: url) }; if case .rendering = phase { return }; phase = .idle }
    private func render() {
        phase = .rendering
        Task {
            do { phase = .ready(try await CaptionBurnInService().export(videoURL: videoURL, document: document, preset: preset, effects: effects)) }
            catch { phase = .failed(error.localizedDescription) }
        }
    }
    private func save(_ url: URL) {
        phase = .saving
        Task { do { try await VideoLibrarySaver().save(url); phase = .saved(url) } catch { phase = .ready(url); phase = .failed(error.localizedDescription) } }
    }
}

enum CaptionTime {
    static func format(_ time: TimeInterval) -> String { String(format: "%d:%02d", Int(max(0, time)) / 60, Int(max(0, time)) % 60) }
}
