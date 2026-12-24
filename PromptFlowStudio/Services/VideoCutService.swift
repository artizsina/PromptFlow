import AVFoundation
import Foundation

/// The parts of a take to keep: everything between the trimmed start and end, minus the parts cut out of the middle.
struct VideoCutPlan: Equatable, Sendable {
    var start: TimeInterval
    var end: TimeInterval
    var cuts: [ClosedRange<TimeInterval>] = []

    init(duration: TimeInterval) { start = 0; end = duration }

    /// The shortest part worth keeping or cutting, so a stray tap doesn't leave a flicker of video.
    static let minimumPart: TimeInterval = 0.1

    /// The kept parts in order, each at least `minimumPart` long.
    var keptRanges: [ClosedRange<TimeInterval>] {
        var ranges: [ClosedRange<TimeInterval>] = []
        var cursor = start
        for cut in cuts.map({ max(start, $0.lowerBound)...min(end, $0.upperBound) }).filter({ $0.upperBound > $0.lowerBound }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if cut.lowerBound - cursor >= Self.minimumPart { ranges.append(cursor...cut.lowerBound) }
            cursor = max(cursor, cut.upperBound)
        }
        if end - cursor >= Self.minimumPart { ranges.append(cursor...end) }
        return ranges
    }

    var keptDuration: TimeInterval { keptRanges.reduce(0) { $0 + $1.upperBound - $1.lowerBound } }

    /// True when the plan keeps the whole take of `duration` seconds, so there is nothing to do.
    func keepsEverything(of duration: TimeInterval) -> Bool {
        let ranges = keptRanges
        return ranges.count == 1 && ranges[0].lowerBound <= 0.01 && ranges[0].upperBound >= duration - 0.01
    }

    /// Where a moment of the take ends up after cutting, or nil when it was cut out.
    func newTime(for time: TimeInterval) -> TimeInterval? {
        var offset: TimeInterval = 0
        for range in keptRanges {
            if range.contains(time) { return offset + time - range.lowerBound }
            offset += range.upperBound - range.lowerBound
        }
        return nil
    }

    /// The captions moved to their new times. Words in a cut part go, and so does a caption left with no words.
    func apply(to document: CaptionDocument) -> CaptionDocument {
        let ranges = keptRanges
        var segments: [CaptionSegment] = []
        for segment in document.orderedSegments {
            var value = segment
            if !segment.timedWords.isEmpty {
                let kept = segment.timedWords.sorted { $0.order < $1.order }.compactMap { word -> TimedCaptionWord? in
                    let middle = (word.startTime + word.endTime) / 2
                    guard let range = ranges.first(where: { $0.contains(middle) }), let start = newTime(for: max(range.lowerBound, word.startTime)), let end = newTime(for: min(range.upperBound, word.endTime)) else { return nil }
                    var moved = word; moved.startTime = start; moved.endTime = max(start, end); return moved
                }
                guard let first = kept.first, let last = kept.last else { continue }
                value.timedWords = kept.enumerated().map { index, word in var moved = word; moved.order = index; return moved }
                value.text = kept.map(\.text).joined(separator: " ")
                value.startTime = first.startTime
                value.endTime = max(last.endTime, first.startTime + Self.minimumPart)
            } else {
                // A caption without word times keeps the part of it that is left.
                let pieces = ranges.compactMap { range -> ClosedRange<TimeInterval>? in
                    let lower = max(range.lowerBound, segment.startTime), upper = min(range.upperBound, segment.endTime)
                    return upper - lower >= Self.minimumPart ? lower...upper : nil
                }
                guard let first = pieces.first, let last = pieces.last, let start = newTime(for: first.lowerBound), let end = newTime(for: last.upperBound) else { continue }
                value.startTime = start; value.endTime = end
            }
            segments.append(value)
        }
        return CaptionDocument(segments: segments.enumerated().map { index, segment in var value = segment; value.order = index; return value })
    }
}

enum VideoCutError: LocalizedError {
    case nothingKept, exportFailed(String)
    var errorDescription: String? {
        switch self {
        case .nothingKept: "Keep at least a moment of the video."
        case let .exportFailed(message): "The video couldn't be trimmed: \(message)"
        }
    }
}

/// Makes a new video file from the kept parts of a take, picture and sound together.
enum VideoCutService {
    static func export(_ source: URL, plan: VideoCutPlan) async throws -> URL {
        let ranges = plan.keptRanges
        guard !ranges.isEmpty else { throw VideoCutError.nothingKept }
        let asset = AVURLAsset(url: source)
        let composition = AVMutableComposition()
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let videoTrack = videoTracks.isEmpty ? nil : composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        let audioTrack = audioTracks.isEmpty ? nil : composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        if let source = videoTracks.first { videoTrack?.preferredTransform = try await source.load(.preferredTransform) }
        var cursor = CMTime.zero
        for range in ranges {
            let timeRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600), end: CMTime(seconds: range.upperBound, preferredTimescale: 600))
            if let source = videoTracks.first { try videoTrack?.insertTimeRange(timeRange, of: source, at: cursor) }
            if let source = audioTracks.first { try audioTrack?.insertTimeRange(timeRange, of: source, at: cursor) }
            cursor = cursor + timeRange.duration
        }
        let isAudioOnly = videoTracks.isEmpty
        guard let session = AVAssetExportSession(asset: composition, presetName: isAudioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality) else { throw VideoCutError.exportFailed("No export session.") }
        let destination = source.deletingLastPathComponent().appendingPathComponent(UUID().uuidString).appendingPathExtension(isAudioOnly ? "m4a" : "mov")
        do { try await session.export(to: destination, as: isAudioOnly ? .m4a : .mov) } catch { throw VideoCutError.exportFailed(error.localizedDescription) }
        return destination
    }
}
