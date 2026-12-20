import SwiftUI

struct CaptionTimelineBlock: View {
    let segment: CaptionSegment
    let width: CGFloat
    let isSelected: Bool
    let isActive: Bool
    let pointsPerSecond: Double
    let select: () -> Void
    let move: (TimeInterval) -> Void
    let changeStart: (TimeInterval) -> Void
    let changeEnd: (TimeInterval) -> Void
    @State private var moveTranslation: CGFloat = 0
    @State private var startTranslation: CGFloat = 0
    @State private var endTranslation: CGFloat = 0

    var body: some View {
        ZStack {
            Button(action: select) { Text(width > 90 ? segment.text : "").font(.caption2.weight(.medium)).lineLimit(2).padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle()) }.buttonStyle(.plain)
            HStack(spacing: 0) { edgeHandle(label: "Adjust caption start").gesture(DragGesture().onChanged { startTranslation = $0.translation.width }.onEnded { changeStart(segment.startTime + $0.translation.width / pointsPerSecond); startTranslation = 0 }); Spacer(minLength: 0); Image(systemName: "arrow.left.and.right").font(.caption2).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle()).gesture(DragGesture().onChanged { moveTranslation = $0.translation.width }.onEnded { move($0.translation.width / pointsPerSecond); moveTranslation = 0 }).accessibilityLabel("Move caption block"); Spacer(minLength: 0); edgeHandle(label: "Adjust caption end").gesture(DragGesture().onChanged { endTranslation = $0.translation.width }.onEnded { changeEnd(segment.endTime + $0.translation.width / pointsPerSecond); endTranslation = 0 }) }
        }
        .frame(width: width + endTranslation - startTranslation, height: 54)
        .offset(x: moveTranslation + startTranslation)
        .background(isActive ? Color.accentColor : (isSelected ? Color.accentColor.opacity(0.65) : StudioTheme.elevated), in: RoundedRectangle(cornerRadius: 7))
        .foregroundStyle(isActive || isSelected ? Color.white : Color.primary)
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(isSelected ? Color.white.opacity(0.8) : StudioTheme.separator, lineWidth: isSelected ? 2 : 0.5))
        .accessibilityElement(children: .combine).accessibilityLabel("Caption from \(time(segment.startTime)) to \(time(segment.endTime)): \(segment.text)").accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    private func edgeHandle(label: String) -> some View { Capsule().fill(Color.white.opacity(isSelected ? 0.9 : 0.35)).frame(width: 5, height: 36).frame(width: 44, height: 48).contentShape(Rectangle()).accessibilityLabel(label) }
    private func time(_ value: TimeInterval) -> String { String(format: "%.3f seconds", value) }
}
