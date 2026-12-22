import SwiftUI

struct CaptionEditorView: View {
    let editing: CaptionTimelineEditingService
    @Binding var selectedSegmentID: UUID?
    @Binding var selectedIDs: Set<UUID>
    @Binding var playhead: TimeInterval
    @Binding var preset: CaptionPreset
    @Binding var timelineZoom: Double
    @State private var query = ""
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("\(editing.document.segments.count) caption sections").font(StudioType.metadata).foregroundStyle(.secondary); if !selectedIDs.isEmpty { StudioStatusBadge(title: "\(selectedIDs.count) selected", color: .accentColor); Button("Apply Global Style") { for id in selectedIDs { editing.setStyleOverride(id: id, override: nil) } }.buttonStyle(.borderless) }; Spacer(); Button { editing.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.keyboardShortcut("z").disabled(!editing.canUndo); Button { editing.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!editing.canRedo) }.padding(.horizontal, 12).frame(minHeight: 42).background(StudioTheme.panel)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { transcript.frame(minWidth: 280, idealWidth: 340, maxWidth: 380); Divider(); workspace.frame(minWidth: 560) }
                VStack(spacing: 0) { workspace; Divider(); transcript.frame(minHeight: 260, idealHeight: 340) }
            }
            Divider()
            CaptionTimelineView(document: editing.document, playhead: $playhead, selectedSegmentID: $selectedSegmentID, zoom: $timelineZoom, onSeek: seek, onMove: { editing.move(id: $0, by: $1) }, onStartChange: { editing.adjustStart(id: $0, to: $1) }, onEndChange: { editing.adjustEnd(id: $0, to: $1) }).frame(height: 118)
        }.background(StudioTheme.canvas)
    }

    private var transcript: some View { CaptionTranscriptList(editing: editing, selectedSegmentID: $selectedSegmentID, selectedIDs: $selectedIDs, query: $query, onSeek: seek) }
    private var workspace: some View {
        VStack(spacing: 0) {
            CaptionPreviewView(document: editing.document, preset: preset, playhead: playhead).frame(minHeight: 270, idealHeight: 270)
            Divider()
            TabView {
                CaptionInspectorView(editing: editing, segmentID: selectedSegmentID, globalPreset: preset).tabItem { Label("Caption", systemImage: "captions.bubble") }
                CaptionStylePicker(preset: $preset).tabItem { Label("Global Style", systemImage: "paintbrush") }
                CaptionExportView(document: editing.document).tabItem { Label("Export", systemImage: "square.and.arrow.up") }
            }.frame(minHeight: 300, idealHeight: 340)
        }
    }
    private func seek(_ time: TimeInterval) { playhead = max(0, time); onSeek(playhead) }
}

extension CaptionDocument {
    static let sample: CaptionDocument = {
        let words = [TimedCaptionWord(startTime: 0, endTime: 0.6, text: "Shape", order: 0), TimedCaptionWord(startTime: 0.6, endTime: 1.1, text: "your", order: 1), TimedCaptionWord(startTime: 1.1, endTime: 1.8, text: "story", order: 2)]
        return CaptionDocument(segments: [CaptionSegment(startTime: 0, endTime: 1.8, text: "Shape your story", confidence: 0.98, order: 0, timedWords: words, source: .autoCaption), CaptionSegment(startTime: 2, endTime: 4.5, text: "Then share it with confidence.", confidence: 0.96, order: 1, source: .autoCaption)])
    }()
}
