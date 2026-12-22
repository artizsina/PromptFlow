import Foundation

enum CaptionSource: String, Codable, CaseIterable, Sendable { case none, prompterScript, speechRecognition, alignedPrompterScript, importedSRT, importedWebVTT }
enum TranscriptionStatus: String, Codable, Sendable { case notRequested, requestingPermission, transcribing, completed, cancelled, permissionDenied, unavailable, failed }
enum CaptionAlignmentStatus: String, Codable, Sendable { case notRequested, aligning, aligned, needsReview, unavailable, failed }

struct CaptionTrack: Codable, Equatable, Sendable {
    var id: UUID
    var videoID: UUID?
    var source: CaptionSource
    var document: CaptionDocument
    var languageCode: String?
    var createdAt: Date
    var modifiedAt: Date
    var segments: [CaptionSegment] {
        get { document.segments }
        set { document.segments = newValue; modifiedAt = .now }
    }
    init(id: UUID = UUID(), videoID: UUID? = nil, source: CaptionSource, document: CaptionDocument, languageCode: String? = nil, createdAt: Date = .now, modifiedAt: Date = .now) { self.id = id; self.videoID = videoID; self.source = source; self.document = document; self.languageCode = languageCode; self.createdAt = createdAt; self.modifiedAt = modifiedAt }

    private enum CodingKeys: String, CodingKey { case id, videoID, source, document, languageCode, createdAt, modifiedAt }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(); videoID = try values.decodeIfPresent(UUID.self, forKey: .videoID); source = try values.decode(CaptionSource.self, forKey: .source); document = try values.decode(CaptionDocument.self, forKey: .document); languageCode = try values.decodeIfPresent(String.self, forKey: .languageCode); createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? .now; modifiedAt = try values.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? createdAt
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id); try values.encodeIfPresent(videoID, forKey: .videoID); try values.encode(source, forKey: .source); try values.encode(document, forKey: .document); try values.encodeIfPresent(languageCode, forKey: .languageCode); try values.encode(createdAt, forKey: .createdAt); try values.encode(modifiedAt, forKey: .modifiedAt)
    }
}
