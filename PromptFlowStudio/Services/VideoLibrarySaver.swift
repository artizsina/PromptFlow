import Foundation
import Photos

enum VideoSaveError: LocalizedError {
    case missingFile, notAuthorized
    var errorDescription: String? {
        switch self {
        case .missingFile: "The video file could not be found."
        case .notAuthorized: "Allow PromptFlow Studio to add to Photos in your device's privacy settings, then try again."
        }
    }
}

/// Copies a finished video to the user's photo library. Asks only for permission to add, never to read.
struct VideoLibrarySaver: Sendable {
    nonisolated func save(_ url: URL) async throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw VideoSaveError.missingFile }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw VideoSaveError.notAuthorized }
        // Photos runs this block on its own queue, so it must not inherit the main actor.
        try await PHPhotoLibrary.shared().performChanges { @Sendable in _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }
    }
}
