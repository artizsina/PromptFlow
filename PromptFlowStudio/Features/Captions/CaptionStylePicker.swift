import SwiftUI

struct CaptionStylePicker: View {
    @Binding var preset: CaptionPreset
    private let safeFonts = ["System", "System Rounded", "System Serif", "System Monospaced"]

    var body: some View {
        Form {
            Section("Preset") { Picker("Style", selection: $preset.name) { ForEach(CaptionPreset.builtIns) { Text($0.name).tag($0.name) } }.onChange(of: preset.name) { _, name in if let selected = CaptionPreset.builtIns.first(where: { $0.name == name }) { preset = selected } } }
            Section("Type") { Picker("Font", selection: $preset.fontFamily) { ForEach(safeFonts, id: \.self, content: Text.init) }; Picker("Weight", selection: $preset.fontWeight) { ForEach(CaptionFontWeight.allCases) { Text($0.rawValue.capitalized).tag($0) } }; LabeledContent("Size") { Slider(value: $preset.fontSize, in: 18...72); Text("\(Int(preset.fontSize))") }; LabeledContent("Letter spacing") { Slider(value: $preset.letterSpacing, in: -1...5) }; Picker("Alignment", selection: $preset.textAlignment) { ForEach(CaptionTextAlignment.allCases) { Text($0.rawValue.capitalized).tag($0) } } }
            Section("Layout") { Stepper("Words per line: \(preset.maximumWordsPerLine)", value: $preset.maximumWordsPerLine, in: 1...12); Picker("Lines", selection: $preset.lineMode) { Text("One").tag(CaptionLineMode.oneLine); Text("Two").tag(CaptionLineMode.twoLines) }; Picker("Position", selection: $preset.screenPosition) { ForEach(CaptionScreenPosition.allCases) { Text(label($0.rawValue)).tag($0) } }; Picker("Highlight", selection: $preset.highlightMode) { ForEach(CaptionHighlightMode.allCases) { Text($0.rawValue.capitalized).tag($0) } } }
            Section("Treatment") { CaptionColorControl(title: "Text", color: $preset.textColor); CaptionColorControl(title: "Highlight", color: $preset.highlightColor); CaptionColorControl(title: "Background", color: $preset.backgroundColor); LabeledContent("Background opacity") { Slider(value: $preset.backgroundOpacity, in: 0...1) }; LabeledContent("Outline") { Slider(value: $preset.outlineWidth, in: 0...5) }; LabeledContent("Shadow") { Slider(value: $preset.shadowRadius, in: 0...12) }; LabeledContent("Corners") { Slider(value: $preset.cornerRadius, in: 0...24) } }
        }.formStyle(.grouped)
    }
    private func label(_ raw: String) -> String { raw == "lowerThird" ? "Lower Third" : raw.capitalized }
}

private struct CaptionColorControl: View {
    let title: String
    @Binding var color: CaptionColor
    private let palette: [CaptionColor] = [.white, .black, .yellow, CaptionColor(red: 0.25, green: 0.82, blue: 1), CaptionColor(red: 1, green: 0.3, blue: 0.35)]
    var body: some View { LabeledContent(title) { HStack { ForEach(Array(palette.enumerated()), id: \.offset) { _, choice in Button { color = choice } label: { Circle().fill(Color(red: choice.red, green: choice.green, blue: choice.blue)).frame(width: 24, height: 24).overlay(Circle().stroke(color == choice ? Color.accentColor : StudioTheme.separator, lineWidth: color == choice ? 3 : 1)) }.buttonStyle(.plain).accessibilityLabel("Set \(title.lowercased()) color") } } } }
}

