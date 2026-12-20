import SwiftUI

struct CaptionTimelineView: View {
    let document: CaptionDocument
    @Binding var playhead: TimeInterval
    @Binding var selectedSegmentID: UUID?
    @Binding var zoom: Double
    let onSeek: (TimeInterval) -> Void
    let onMove: (UUID, TimeInterval) -> Void
    let onStartChange: (UUID, TimeInterval) -> Void
    let onEndChange: (UUID, TimeInterval) -> Void
    @State private var playheadDragStart: TimeInterval?

    var body: some View {
        VStack(spacing: 6) {
            HStack { Text("Caption Track").font(StudioType.metadata).foregroundStyle(.secondary); Spacer(); Button { zoom = max(0.5, zoom - 0.25) } label: { Image(systemName: "minus.magnifyingglass") }.accessibilityLabel("Zoom out timeline"); Slider(value: $zoom, in: 0.5...4).frame(width: 110).accessibilityLabel("Timeline zoom"); Button { zoom = min(4, zoom + 0.25) } label: { Image(systemName: "plus.magnifyingglass") }.accessibilityLabel("Zoom in timeline") }.buttonStyle(.borderless).padding(.horizontal, 12)
            GeometryReader { viewport in
                let pointsPerSecond = 72 * zoom
                let width = max(viewport.size.width, max(1, document.duration) * pointsPerSecond + 40)
                ScrollView(.horizontal, showsIndicators: true) {
                    ZStack(alignment: .leading) {
                        StudioTheme.panel
                        ForEach(document.orderedSegments) { segment in
                            CaptionTimelineBlock(segment: segment, width: max(44, segment.duration * pointsPerSecond), isSelected: selectedSegmentID == segment.id, isActive: segment.contains(playhead), pointsPerSecond: pointsPerSecond, select: { selectedSegmentID = segment.id; onSeek(segment.startTime) }, move: { onMove(segment.id, $0) }, changeStart: { onStartChange(segment.id, $0) }, changeEnd: { onEndChange(segment.id, $0) })
                                .offset(x: segment.startTime * pointsPerSecond + 20, y: 10)
                        }
                        PlayheadView().offset(x: min(width - 22, playhead * pointsPerSecond + 9)).gesture(DragGesture(minimumDistance: 0).onChanged { value in if playheadDragStart == nil { playheadDragStart = playhead }; let time = min(max(0, (playheadDragStart ?? playhead) + value.translation.width / pointsPerSecond), document.duration); onSeek(time); selectedSegmentID = document.segment(at: time)?.id }.onEnded { _ in playheadDragStart = nil })
                    }.frame(width: width, height: 76)
                }
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Editable caption timeline")
    }
}

private struct PlayheadView: View {
    var body: some View { ZStack(alignment: .top) { Rectangle().fill(Color.red).frame(width: 2, height: 68); Image(systemName: "arrowtriangle.down.fill").font(.caption).foregroundStyle(.red).offset(y: -2) }.frame(width: 44, height: 72).contentShape(Rectangle()).accessibilityLabel("Playhead") }
}
