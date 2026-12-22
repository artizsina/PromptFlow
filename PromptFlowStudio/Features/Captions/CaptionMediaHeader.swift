import AVKit
import SwiftUI

struct CaptionMediaHeader: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let title: String
    let playback: MediaPlaybackController
    let importProgress: Double?
    let importVideo: () -> Void
    let replaceVideo: () -> Void
    let removeVideo: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            let compact = sizeClass == .compact
            let layout = compact ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Group { if playback.url == nil { Image(systemName: "video.badge.plus").font(.system(size: 36, weight: .light)).foregroundStyle(.secondary) } else { VideoPlayer(player: playback.player) } }
                    .frame(maxWidth: compact ? .infinity : 180).frame(height: compact ? 200 : 102).background(.black, in: RoundedRectangle(cornerRadius: 10)).clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 10) {
                    HStack { VStack(alignment: .leading, spacing: 3) { Text(title).font(StudioType.cardTitle); Text(playback.url == nil ? "No video selected" : format(playback.duration)).font(StudioType.metadata).foregroundStyle(.secondary) }; Spacer(); Menu { Button("Import Another Video", action: replaceVideo).disabled(playback.url == nil); Button("Remove Video", role: .destructive, action: removeVideo).disabled(playback.url == nil) } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 44) }.accessibilityLabel("Video options") }
                    if let importProgress { ProgressView(value: importProgress) { Text("Importing video…").font(.caption) } }
                    else if playback.url == nil { Button(action: importVideo) { Label("Import Video", systemImage: "square.and.arrow.down") }.buttonStyle(.borderedProminent) }
                    else { HStack { Button { playback.togglePlayback() } label: { Label(playback.isPlaying ? "Pause" : "Review Recording", systemImage: playback.isPlaying ? "pause.fill" : "play.fill") }.buttonStyle(.bordered); Slider(value: Binding(get: { playback.currentTime }, set: { playback.seek(to: $0) }), in: 0...max(0.01, playback.duration)); Text("\(format(playback.currentTime)) / \(format(playback.duration))").font(StudioType.metadata).monospacedDigit().foregroundStyle(.secondary) } }
                }
            }
            if let url = playback.url, importProgress == nil { VideoSaveBar(url: url).id(url) }
        }.padding(14).background(StudioTheme.panel)
    }
    private func format(_ time: TimeInterval) -> String { String(format: "%02d:%02d", Int(time) / 60, Int(time) % 60) }
}
