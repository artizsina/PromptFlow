import SwiftUI

struct CaptionInspectorView: View {
    let editing: CaptionTimelineEditingService
    let segmentID: UUID?
    let globalPreset: CaptionPreset
    private var segment: CaptionSegment? { guard let segmentID else { return nil }; return editing.document.segments.first { $0.id == segmentID } }
    var body: some View {
        if let segment, let segmentID {
            VStack(spacing: 0) {
                CaptionSegmentEditor(editing: editing, segmentID: segmentID)
                Divider()
                Form {
                    Section("Inspector") { LabeledContent("Source", value: sourceName(segment.source)); LabeledContent("Confidence", value: segment.confidence ?? 0, format: .percent.precision(.fractionLength(0))); LabeledContent("Words per line") { Text("\(min(globalPreset.maximumWordsPerLine, segment.text.split(whereSeparator: \.isWhitespace).count))") }; LabeledContent("Line limit") { Text(globalPreset.lineMode == .oneLine ? "1" : "2") } }
                    Section("Overrides") { Toggle("Individual style", isOn: Binding(get: { self.segment?.styleOverride != nil }, set: { editing.setStyleOverride(id: segmentID, override: $0 ? CaptionStyleOverride(presetID: globalPreset.id, fontSize: globalPreset.fontSize) : nil) })); if segment.styleOverride != nil { LabeledContent("Font size") { Slider(value: Binding(get: { self.segment?.styleOverride?.fontSize ?? globalPreset.fontSize }, set: { editing.setStyleOverride(id: segmentID, override: CaptionStyleOverride(presetID: globalPreset.id, fontSize: $0, textColor: self.segment?.styleOverride?.textColor)) }), in: 18...72); Text("\(Int(self.segment?.styleOverride?.fontSize ?? globalPreset.fontSize))") } }; Picker("Animation", selection: Binding(get: { self.segment?.animationOverride ?? .global }, set: { editing.setStyleOverride(id: segmentID, override: self.segment?.styleOverride, animation: $0) })) { ForEach(CaptionAnimationOverride.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } } }
                }.formStyle(.grouped)
            }
        } else { StudioEmptyState(title: "Caption Inspector", message: "Select an individual caption to view source, confidence, style, and animation overrides.", systemImage: "sidebar.right") }
    }
    private func sourceName(_ source: CaptionSegmentSource) -> String { switch source { case .prompterScript: "Prompter Script"; case .autoCaption: "Auto Caption"; case .importedSubtitle: "Imported Subtitle"; case .manual: "Manual" } }
}
