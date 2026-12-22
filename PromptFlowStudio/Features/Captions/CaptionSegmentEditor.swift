import SwiftUI

struct CaptionSegmentEditor: View {
    let editing: CaptionTimelineEditingService
    let segmentID: UUID
    @State private var splitAfterWord = 0
    var frameRate = 30.0

    private var segment: CaptionSegment? { editing.document.segments.first { $0.id == segmentID } }
    var body: some View {
        if let segment {
            Form {
                Section("Selected Caption") {
                    TextField("Text", text: Binding(get: { self.segment?.text ?? "" }, set: { editing.updateText(id: segmentID, text: $0) }), axis: .vertical).lineLimit(2...5)
                    LabeledContent("Start") { TextField("Start", value: Binding(get: { self.segment?.startTime ?? 0 }, set: { editing.adjustStart(id: segmentID, to: $0) }), format: .number.precision(.fractionLength(3))).frame(width: 90).multilineTextAlignment(.trailing) }
                    LabeledContent("End") { TextField("End", value: Binding(get: { self.segment?.endTime ?? 0 }, set: { editing.adjustEnd(id: segmentID, to: $0) }), format: .number.precision(.fractionLength(3))).frame(width: 90).multilineTextAlignment(.trailing) }
                    LabeledContent("Duration", value: segment.duration, format: .number.precision(.fractionLength(3)))
                    if segment.text.split(whereSeparator: \.isWhitespace).count > 1 { Picker("Split after", selection: $splitAfterWord) { ForEach(0..<(segment.text.split(whereSeparator: \.isWhitespace).count - 1), id: \.self) { index in Text(segment.text.split(whereSeparator: \.isWhitespace)[index]).tag(index) } }; Button("Split Caption") { editing.split(id: segmentID, afterWord: splitAfterWord) } }
                }
                Section("Operations") { HStack { Button("Merge Previous") { editing.mergePrevious(id: segmentID) }; Button("Merge Next") { editing.mergeNext(id: segmentID) } }; HStack { Button("Duplicate") { editing.duplicate(id: segmentID) }; Button("Delete", role: .destructive) { editing.delete(id: segmentID) } }; Button("Reset from Transcript") { editing.resetText(id: segmentID) } }
                Section("Frame Nudge") { HStack { Button { editing.moveOneFrame(id: segmentID, direction: -1, frameRate: frameRate) } label: { Label("Earlier", systemImage: "backward.frame") }; Button { editing.moveOneFrame(id: segmentID, direction: 1, frameRate: frameRate) } label: { Label("Later", systemImage: "forward.frame") } } }
            }.formStyle(.grouped)
        } else { StudioEmptyState(title: "Select a Caption", message: "Choose a caption block or transcript row to edit its timing and text.", systemImage: "selection.pin.in.out") }
    }
}

