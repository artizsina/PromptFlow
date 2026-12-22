import AVFoundation
import Foundation

enum MediaImportError: Error, Equatable, LocalizedError {
    case unsupportedType, unreadable, noVideoTrack, noAudioTrack, copyFailed, audioExtractionFailed
    var errorDescription: String? { switch self { case .unsupportedType: "Choose a supported movie file."; case .unreadable: "The selected video could not be read."; case .noVideoTrack: "The selected file does not contain a video track."; case .noAudioTrack: "The selected video does not contain an audio track."; case .copyFailed: "The video could not be copied into the media library."; case .audioExtractionFailed: "The video's audio could not be prepared for transcription." } }
}

struct ImportedMedia: Equatable, Sendable { var url: URL; var duration: TimeInterval; var hasAudio: Bool }

struct MediaImportService: Sendable {
    static let supportedExtensions = ["mov", "mp4", "m4v"]

    func validateCandidate(_ url: URL) -> MediaImportError? {
        Self.supportedExtensions.contains(url.pathExtension.lowercased()) ? nil : .unsupportedType
    }

    func importVideo(from sourceURL: URL, progress: @escaping @Sendable (Double) async -> Void = { _ in }) async throws -> ImportedMedia {
        if let error = validateCandidate(sourceURL) { throw error }
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
        await progress(0.1)
        let asset = AVURLAsset(url: sourceURL)
        guard (try? await asset.load(.isPlayable)) == true else { throw MediaImportError.unreadable }
        guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else { throw MediaImportError.noVideoTrack }
        let duration = try await asset.load(.duration).seconds
        let hasAudio = !(try await asset.loadTracks(withMediaType: .audio)).isEmpty
        await progress(0.4)
        let destination = try managedURL(for: sourceURL)
        do { try FileManager.default.copyItem(at: sourceURL, to: destination) } catch { throw MediaImportError.copyFailed }
        await progress(1)
        return ImportedMedia(url: destination, duration: max(0, duration), hasAudio: hasAudio)
    }

    func extractAudio(from videoURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        guard !(try await asset.loadTracks(withMediaType: .audio)).isEmpty else { throw MediaImportError.noAudioTrack }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw MediaImportError.audioExtractionFailed }
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
        do { try await session.export(to: destination, as: .m4a); return destination } catch { throw MediaImportError.audioExtractionFailed }
    }

    private func managedURL(for source: URL) throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("PromptFlowStudio/Media", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension.lowercased())
    }
}
