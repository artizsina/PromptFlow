import Foundation

enum CaptionSegmentationPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case fastSocial = "Fast Social"
    case balanced = "Balanced"
    case comfortableReading = "Comfortable Reading"
    case singleLine = "Single Line"
    case twoLines = "Two Lines"
    var id: Self { self }
}

struct CaptionSegmentationSettings: Codable, Equatable, Sendable {
    var preset: CaptionSegmentationPreset
    var maxWords: Int
    var maxCharacters: Int
    var maxLines: Int
    var silenceThreshold: TimeInterval
    var maxDuration: TimeInterval
    var preservePunctuation: Bool
    var removeFillerWords: Bool
    var preserveExactSpokenWords: Bool
    var speakerLabels: Bool

    init(preset: CaptionSegmentationPreset = .balanced, maxWords: Int = 7, maxCharacters: Int = 42, maxLines: Int = 2, silenceThreshold: TimeInterval = 0.7, maxDuration: TimeInterval = 3.5, preservePunctuation: Bool = true, removeFillerWords: Bool = false, preserveExactSpokenWords: Bool = true, speakerLabels: Bool = false) {
        self.preset = preset; self.maxWords = max(2, maxWords); self.maxCharacters = max(8, maxCharacters); self.maxLines = min(2, max(1, maxLines)); self.silenceThreshold = max(0.1, silenceThreshold); self.maxDuration = max(0.5, maxDuration); self.preservePunctuation = preservePunctuation; self.removeFillerWords = removeFillerWords; self.preserveExactSpokenWords = preserveExactSpokenWords; self.speakerLabels = speakerLabels
    }

    static func settings(for preset: CaptionSegmentationPreset) -> CaptionSegmentationSettings {
        switch preset {
        case .fastSocial: CaptionSegmentationSettings(preset: preset, maxWords: 4, maxCharacters: 26, maxLines: 2, silenceThreshold: 0.4, maxDuration: 1.8)
        case .balanced: CaptionSegmentationSettings(preset: preset)
        case .comfortableReading: CaptionSegmentationSettings(preset: preset, maxWords: 7, maxCharacters: 48, maxLines: 2, silenceThreshold: 0.9, maxDuration: 4.5)
        case .singleLine: CaptionSegmentationSettings(preset: preset, maxWords: 6, maxCharacters: 36, maxLines: 1, silenceThreshold: 0.7, maxDuration: 3)
        case .twoLines: CaptionSegmentationSettings(preset: preset, maxWords: 7, maxCharacters: 44, maxLines: 2, silenceThreshold: 0.7, maxDuration: 3.8)
        }
    }
}
