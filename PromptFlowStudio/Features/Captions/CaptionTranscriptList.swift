import SwiftUI

struct CaptionTranscriptList: View {
    let editing: CaptionTimelineEditingService
    @Binding var selectedSegmentID: UUID?
    @Binding var selectedIDs: Set<UUID>
    @Binding var query: String
    let onSeek: (TimeInterval) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var segments: [CaptionSegment] { editing.document.orderedSegments.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("Search transcript", text: $query).textFieldStyle(.plain); if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Clear transcript search") } }.padding(10).background(StudioTheme.elevated, in: RoundedRectangle(cornerRadius: StudioTheme.compactRadius)).padding(12)
            if segments.isEmpty { StudioEmptyState(title: "No Caption Sections", message: query.isEmpty ? "Run Auto Caption or use the Prompter script to create editable sections." : "No caption text matches this search.", systemImage: "captions.bubble") }
            else { ScrollViewReader { proxy in ScrollView { LazyVStack(spacing: 1) { ForEach(segments) { segment in row(segment).id(segment.id) } }.padding(.horizontal, 8) }.onChange(of: selectedSegmentID) { _, id in if let id { if reduceMotion { proxy.scrollTo(id, anchor: .center) } else { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) } } } } } }
        }.background(StudioTheme.panel)
    }

    private func row(_ segment: CaptionSegment) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Button { if selectedIDs.contains(segment.id) { selectedIDs.remove(segment.id) } else { selectedIDs.insert(segment.id) } } label: { Image(systemName: selectedIDs.contains(segment.id) ? "checkmark.circle.fill" : "circle") }.buttonStyle(.plain).frame(width: 32, height: 32).accessibilityLabel(selectedIDs.contains(segment.id) ? "Remove from selection" : "Add to selection")
            VStack(alignment: .leading, spacing: 5) {
                HStack { Text(time(segment.startTime)).font(StudioType.metadata).monospacedDigit().foregroundStyle(.secondary); Text("–"); Text(time(segment.endTime)).font(StudioType.metadata).monospacedDigit().foregroundStyle(.secondary); Spacer(); if segment.timingStatus == .needsReview { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(StudioTheme.warning).accessibilityLabel("Low-confidence timing") } }
                TextField("Caption text", text: Binding(get: { editing.document.segments.first { $0.id == segment.id }?.text ?? segment.text }, set: { editing.updateText(id: segment.id, text: $0) }), axis: .vertical).textFieldStyle(.plain).lineLimit(1...4)
            }
        }.padding(9).background(selectedSegmentID == segment.id ? StudioTheme.selection : Color.clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle()).onTapGesture { selectedSegmentID = segment.id; onSeek(segment.startTime) }.accessibilityAddTraits(selectedSegmentID == segment.id ? .isSelected : [])
    }
    private func time(_ value: TimeInterval) -> String { String(format: "%.3f", value) }
}
