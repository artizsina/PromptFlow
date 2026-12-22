import AVFoundation
import Observation

@MainActor @Observable final class MediaPlaybackController {
    private(set) var url: URL?
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var isPlaying = false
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
            Task { @MainActor in if let self, let current = self.player.currentItem, itemID == ObjectIdentifier(current) { self.isPlaying = false } }
        }
    }

    func load(_ media: ImportedMedia) {
        url = media.url; duration = media.duration; currentTime = 0; isPlaying = false
        player.replaceCurrentItem(with: AVPlayerItem(url: media.url))
    }
    func togglePlayback() { isPlaying ? pause() : play() }
    func play() { guard player.currentItem != nil else { return }; if duration > 0, currentTime >= duration - 0.05 { seek(to: 0) }; player.play(); isPlaying = true }
    func pause() { player.pause(); isPlaying = false }
    func seek(to time: TimeInterval) { let value = min(max(0, time), max(0, duration)); player.seek(to: CMTime(seconds: value, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero); currentTime = value }
    func removeMedia() { pause(); player.replaceCurrentItem(with: nil); url = nil; currentTime = 0; duration = 0 }
    func tearDown() { if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }; removeMedia() }
}

