@preconcurrency import AVFoundation
import Observation

@MainActor @Observable final class MediaPlaybackController {
    private(set) var url: URL?
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var isPlaying = false
    /// Starts again from the beginning at the end, like a short video feed.
    var loops = false
    /// The look and green screen shown while the video plays.
    private(set) var effects = VideoEffects()
    @ObservationIgnored private var cutout: PersonCutout?
    @ObservationIgnored private var backdrop: Backdrop?
    @ObservationIgnored private var backdropClips: [BackgroundClip] = []
    let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    init() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in self?.currentTime = max(0, time.seconds.isFinite ? time.seconds : 0) }
        }
        // When the video reaches its end, show Play again instead of a Pause that does nothing.
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let itemID = (note.object as AnyObject?).map(ObjectIdentifier.init)
            Task { @MainActor in
                guard let self, let current = self.player.currentItem, itemID == ObjectIdentifier(current) else { return }
                if self.loops { self.seek(to: 0); self.player.play() } else { self.isPlaying = false }
            }
        }
    }

    func load(_ media: ImportedMedia) {
        url = media.url; duration = media.duration; currentTime = 0; isPlaying = false
        player.replaceCurrentItem(with: AVPlayerItem(url: media.url))
        if !effects.isEmpty { applyEffects() }
    }

    func setEffects(_ effects: VideoEffects) {
        guard effects != self.effects else { return }
        self.effects = effects
        applyEffects()
    }

    /// Runs the look and green screen on every frame as it plays, so the screen shows what will be saved.
    private func applyEffects() {
        guard let item = player.currentItem else { return }
        let effects = effects
        guard !effects.isEmpty else { item.videoComposition = nil; return }
        if effects.greenScreen, cutout == nil { cutout = PersonCutout(accurate: false) }
        if effects.clips != backdropClips { backdropClips = effects.clips; backdrop = effects.greenScreen ? Backdrop(effects.clips) : nil }
        if !effects.greenScreen { backdrop = nil; backdropClips = [] }
        let cutout = effects.greenScreen ? cutout : nil, backdrop = backdrop
        Task {
            guard let composition = try? await AVMutableVideoComposition.videoComposition(with: item.asset, applyingCIFiltersWithHandler: { request in
                request.finish(with: effects.apply(to: request.sourceImage, cutout: cutout, backdrop: backdrop, time: request.compositionTime.seconds), context: nil)
            }) else { return }
            // A newer choice or another take may have arrived while this one was being built.
            if self.effects == effects, self.player.currentItem === item { item.videoComposition = composition }
        }
    }
    func togglePlayback() { isPlaying ? pause() : play() }
    func play() { guard player.currentItem != nil else { return }; if duration > 0, currentTime >= duration - 0.05 { seek(to: 0) }; player.play(); isPlaying = true }
    func pause() { player.pause(); isPlaying = false }
    func seek(to time: TimeInterval) { let value = min(max(0, time), max(0, duration)); player.seek(to: CMTime(seconds: value, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero); currentTime = value }
    func removeMedia() { pause(); player.replaceCurrentItem(with: nil); url = nil; currentTime = 0; duration = 0 }
    func tearDown() { if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }; removeMedia() }
}

