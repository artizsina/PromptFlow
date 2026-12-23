import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI

/// The chosen photo or video, filling the record screen behind a window of the camera, so you can see what you're talking about.
/// The window sits where you will be placed in the finished video; the cut-out of you is made afterwards on the Captions screen.
struct RecordingBackdropView: View {
    let background: GreenScreenBackground
    let zoom: Double
    /// Bumped when recording starts, so a background video starts from the top together with the take.
    let restartToken: Int
    @State private var still: CGImage?
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                switch background {
                case .green: Color(red: 0, green: 177 / 255, blue: 64 / 255)
                case .image: if let still { Image(decorative: still, scale: 1).resizable().scaledToFill() }
                case .video: LoopingPlayerView(player: player)
                }
            }
            .scaleEffect(max(1, zoom))
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: background) { load() }
        .onChange(of: restartToken) { player.seek(to: .zero); player.play() }
        .onDisappear { player.pause() }
    }

    private func load() {
        player.pause(); looper = nil; player.removeAllItems(); still = nil
        switch background {
        case .green: break
        case .image(let url):
            if let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) { still = CIContext().createCGImage(image, from: image.extent) }
        case .video(let url):
            player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }
    }
}

#if os(iOS)
private struct LoopingPlayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerView { let view = PlayerView(); view.playerLayer.player = player; view.playerLayer.videoGravity = .resizeAspectFill; return view }
    func updateUIView(_ uiView: PlayerView, context: Context) { uiView.playerLayer.player = player }
    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
#else
private struct LoopingPlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView { let view = NSView(); let layer = AVPlayerLayer(player: player); layer.videoGravity = .resizeAspectFill; view.layer = layer; view.wantsLayer = true; return view }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView.layer as? AVPlayerLayer)?.player = player }
}
#endif

/// Off, Photo or Video, for what shows behind you while you record.
struct RecordingBackdropPicker: View {
    @Binding var background: String
    @Binding var showsBackground: Bool
    @State private var photoItem: PhotosPickerItem?
    @State private var videoItem: PhotosPickerItem?
    @State private var loading = false
    @State private var loadProgress = 0.0

    private var current: GreenScreenBackground { GreenScreenBackgroundStore.decode(background) }
    private var kind: Int { guard showsBackground else { return 0 }; switch current { case .green: return 0; case .image: return 1; case .video: return 2 } }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle").accessibilityHidden(true)
            Button { showsBackground = false } label: { ChipLabel(title: "No Background", systemImage: nil, selected: kind == 0) }.buttonStyle(.plain)
            PhotosPicker(selection: $photoItem, matching: .images, preferredItemEncoding: .current) { ChipLabel(title: "Photo", systemImage: nil, selected: kind == 1) }.buttonStyle(.plain)
            PhotosPicker(selection: $videoItem, matching: .videos, preferredItemEncoding: .current) { ChipLabel(title: "Video", systemImage: nil, selected: kind == 2) }.buttonStyle(.plain)
            if loading { LoadingLabel(progress: loadProgress) }
            Spacer(minLength: 0)
        }
        .onChange(of: photoItem) { _, item in if let item { Task { await pick { await GreenScreenBackgroundStore.savePhoto(item, progress: { loadProgress = $0 }) }; photoItem = nil } } }
        .onChange(of: videoItem) { _, item in if let item { Task { await pick { await GreenScreenBackgroundStore.saveVideo(item, progress: { loadProgress = $0 }) }; videoItem = nil } } }
    }

    private func pick(_ save: () async -> GreenScreenBackground?) async {
        loading = true; loadProgress = 0; defer { loading = false }
        guard let picked = await save() else { return }
        background = GreenScreenBackgroundStore.encode(picked)
        showsBackground = true
    }
}
