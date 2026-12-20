import Foundation

struct CaptionColor: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = min(1, max(0, red)); self.green = min(1, max(0, green)); self.blue = min(1, max(0, blue)); self.alpha = min(1, max(0, alpha))
    }
    static let white = CaptionColor(red: 1, green: 1, blue: 1)
    static let black = CaptionColor(red: 0, green: 0, blue: 0)
    static let yellow = CaptionColor(red: 1, green: 0.82, blue: 0.15)
}

enum CaptionFontWeight: String, Codable, CaseIterable, Identifiable, Sendable { case regular, medium, semibold, bold, heavy; var id: Self { self } }
enum CaptionTextAlignment: String, Codable, CaseIterable, Identifiable, Sendable { case leading, center, trailing; var id: Self { self } }
enum CaptionCapitalization: String, Codable, CaseIterable, Identifiable, Sendable { case original, uppercase, lowercase; var id: Self { self } }
enum CaptionLineMode: String, Codable, CaseIterable, Identifiable, Sendable { case oneLine, twoLines; var id: Self { self } }
enum CaptionScreenPosition: String, Codable, CaseIterable, Identifiable, Sendable { case top, center, lowerThird, bottom; var id: Self { self } }
enum CaptionHighlightMode: String, Codable, CaseIterable, Identifiable, Sendable { case none, line, word; var id: Self { self } }

struct CaptionPreset: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var isBuiltIn: Bool
    var fontFamily: String
    var fontWeight: CaptionFontWeight
    var fontSize: Double
    var lineSpacing: Double
    var letterSpacing: Double
    var textAlignment: CaptionTextAlignment
    var capitalization: CaptionCapitalization
    var maximumWordsPerLine: Int
    var lineMode: CaptionLineMode
    var textColor: CaptionColor
    var highlightColor: CaptionColor
    var backgroundColor: CaptionColor
    var backgroundOpacity: Double
    var outlineWidth: Double
    var shadowRadius: Double
    var cornerRadius: Double
    var screenPosition: CaptionScreenPosition
    var highlightMode: CaptionHighlightMode

    init(id: UUID = UUID(), name: String, isBuiltIn: Bool = false, fontFamily: String = "System Rounded", fontWeight: CaptionFontWeight = .semibold, fontSize: Double = 42, lineSpacing: Double = 6, letterSpacing: Double = 0, textAlignment: CaptionTextAlignment = .center, capitalization: CaptionCapitalization = .original, maximumWordsPerLine: Int = 6, lineMode: CaptionLineMode = .twoLines, textColor: CaptionColor = .white, highlightColor: CaptionColor = .yellow, backgroundColor: CaptionColor = .black, backgroundOpacity: Double = 0.55, outlineWidth: Double = 0, shadowRadius: Double = 3, cornerRadius: Double = 10, screenPosition: CaptionScreenPosition = .lowerThird, highlightMode: CaptionHighlightMode = .word) {
        self.id = id; self.name = name; self.isBuiltIn = isBuiltIn; self.fontFamily = fontFamily; self.fontWeight = fontWeight; self.fontSize = max(12, fontSize); self.lineSpacing = max(0, lineSpacing); self.letterSpacing = letterSpacing; self.textAlignment = textAlignment; self.capitalization = capitalization; self.maximumWordsPerLine = max(1, maximumWordsPerLine); self.lineMode = lineMode; self.textColor = textColor; self.highlightColor = highlightColor; self.backgroundColor = backgroundColor; self.backgroundOpacity = min(1, max(0, backgroundOpacity)); self.outlineWidth = max(0, outlineWidth); self.shadowRadius = max(0, shadowRadius); self.cornerRadius = max(0, cornerRadius); self.screenPosition = screenPosition; self.highlightMode = highlightMode
    }

    static let builtIns: [CaptionPreset] = [
        CaptionPreset(name: "Clean Minimal", isBuiltIn: true, fontWeight: .medium, fontSize: 38, backgroundOpacity: 0.35, highlightMode: .none),
        CaptionPreset(name: "Bold Creator", isBuiltIn: true, fontWeight: .heavy, fontSize: 50, capitalization: .uppercase, maximumWordsPerLine: 4, backgroundOpacity: 0.15, outlineWidth: 2),
        CaptionPreset(name: "News Lower Third", isBuiltIn: true, fontFamily: "System", fontWeight: .bold, fontSize: 34, textAlignment: .leading, maximumWordsPerLine: 8, backgroundOpacity: 0.82, cornerRadius: 2, screenPosition: .lowerThird, highlightMode: .line),
        CaptionPreset(name: "Karaoke", isBuiltIn: true, fontWeight: .bold, fontSize: 46, highlightColor: CaptionColor(red: 0.25, green: 0.82, blue: 1), backgroundOpacity: 0.25, highlightMode: .word),
        CaptionPreset(name: "Podcast", isBuiltIn: true, fontWeight: .semibold, fontSize: 40, maximumWordsPerLine: 7, backgroundOpacity: 0.68, screenPosition: .bottom, highlightMode: .line),
        CaptionPreset(name: "Cinematic", isBuiltIn: true, fontFamily: "System Serif", fontWeight: .medium, fontSize: 36, letterSpacing: 1.2, maximumWordsPerLine: 8, backgroundOpacity: 0, shadowRadius: 6, screenPosition: .bottom, highlightMode: .none),
        CaptionPreset(name: "High Contrast", isBuiltIn: true, fontWeight: .bold, fontSize: 44, maximumWordsPerLine: 5, backgroundOpacity: 0.92, outlineWidth: 1, shadowRadius: 0, highlightMode: .word)
    ]
}

