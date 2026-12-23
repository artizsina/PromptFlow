import SwiftUI

struct CaptionPreviewView: View {
    let document: CaptionDocument
    let preset: CaptionPreset
    let playhead: TimeInterval
    /// Draws only the caption, with no dark card behind it, for laying over a playing video.
    var overVideo = false
    /// Caption sizes are set for a 390-point-wide frame; this scales them to the frame actually shown.
    var scale: Double = 1
    /// When set, tapping the caption drawn over the video calls this, and taps elsewhere pass through.
    var onTap: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let renderer = CaptionRenderer()

    var body: some View {
        let state = renderer.render(document: document, at: playhead, preset: preset)
        if overVideo {
            if !state.lines.isEmpty {
                caption(state)
                    .contentShape(Rectangle())
                    .onTapGesture { onTap?() }
                    .accessibilityAddTraits(onTap == nil ? [] : .isButton)
                    .accessibilityHint(onTap == nil ? "" : "Edit this caption")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: previewAlignment)
                    .padding(.horizontal, 12 * scale).padding(.vertical, (preset.screenPosition == .lowerThird ? 60 : 20) * scale)
                    .allowsHitTesting(onTap != nil)
            }
        } else { card(state) }
    }

    private func card(_ state: RenderableCaptionState) -> some View {
        ZStack {
            Color(red: 0.08, green: 0.09, blue: 0.11)
            Image(systemName: "person.crop.rectangle").font(.system(size: 80, weight: .ultraLight)).foregroundStyle(.white.opacity(0.08)).accessibilityHidden(true)
            caption(state).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: previewAlignment)
                .padding(.horizontal, 28).padding(.vertical, preset.screenPosition == .lowerThird ? 44 : 24)
        }.clipShape(RoundedRectangle(cornerRadius: StudioTheme.radius, style: .continuous)).padding(16).animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: state)
    }

    @ViewBuilder private func caption(_ state: RenderableCaptionState) -> some View {
        if state.lines.isEmpty { Text("Caption preview").font(.title2.weight(.semibold)).foregroundStyle(.white.opacity(0.45)) }
        else {
            let preset = state.preset
            if preset.effect == .single, let line = state.lines.first, let word = line.words.first {
                // One word, shrunk to fit if it is long, with room left at the sides for it to pop in bigger.
                wordView(word, in: line, preset: preset)
                    .lineLimit(1).minimumScaleFactor(0.3)
                    .padding(.horizontal, 54 * scale)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10 * scale)
            } else {
            VStack(spacing: preset.lineSpacing * scale) {
                ForEach(state.lines) { line in
                    CaptionWordFlow(alignment: preset.textAlignment, spacing: spaceWidth(preset), lineSpacing: preset.lineSpacing * scale) {
                        ForEach(line.words) { word in wordView(word, in: line, preset: preset) }
                    }.frame(maxWidth: .infinity, alignment: lineAlignment)
                }
            }
            .padding(.horizontal, 14 * scale).padding(.vertical, 10 * scale)
            .background(color(preset.backgroundColor).opacity(preset.backgroundOpacity), in: RoundedRectangle(cornerRadius: preset.cornerRadius * scale))
            .shadow(color: .black.opacity(0.65), radius: preset.shadowRadius * scale)
            }
        }
    }

    /// One word, drawn with the style's effect when it is the word being said.
    @ViewBuilder private func wordView(_ word: RenderableCaptionWord, in line: RenderableCaptionLine, preset: CaptionPreset) -> some View {
        let active = word.isHighlighted || line.isHighlighted
        let highlight = color(preset.highlightColor)
        let outline = preset.outlineWidth * scale
        let text = Text(word.text).font(font(preset)).tracking(preset.letterSpacing * scale)
        switch preset.effect {
        case .color:
            outlined(text.foregroundStyle(active ? highlight : color(preset.textColor)), width: outline)
        case .pop:
            outlined(text.foregroundStyle(active ? highlight : color(preset.textColor)), width: outline)
                .scaleEffect(word.isHighlighted ? 1.25 : 1)
                .zIndex(word.isHighlighted ? 1 : 0)
        case .box:
            Group {
                if active { text.foregroundStyle(Self.readableText(on: preset.highlightColor)) }
                else { outlined(text.foregroundStyle(color(preset.textColor)), width: outline) }
            }
            // The box is drawn outside the word's own space, so the line does not shift as it moves.
            .background { RoundedRectangle(cornerRadius: 8 * scale, style: .continuous).fill(active ? highlight : .clear).padding(.horizontal, -7 * scale).padding(.vertical, -2 * scale) }
            .zIndex(active ? 1 : 0)
        case .glow:
            outlined(text.foregroundStyle(active ? Color.white : color(preset.textColor)), width: outline)
                .shadow(color: active ? highlight : .clear, radius: 6 * scale)
                .shadow(color: active ? highlight : .clear, radius: 14 * scale)
                .shadow(color: active ? highlight : .clear, radius: 22 * scale)
        case .underline:
            outlined(text.foregroundStyle(color(preset.textColor)), width: outline)
                .overlay(alignment: .bottom) { Capsule().fill(highlight).frame(height: 5 * scale).offset(y: 4 * scale).opacity(active ? 1 : 0) }
        case .single:
            outlined(text.foregroundStyle(highlight), width: outline)
                .shadow(color: .black.opacity(0.6), radius: 0, x: 0, y: 3 * scale)
                .scaleEffect(1.4 - 0.4 * word.settle)
        case .reveal:
            outlined(text.foregroundStyle(active ? highlight : color(preset.textColor)), width: outline)
                .opacity(active || word.isSpoken || preset.highlightMode != .word ? 1 : 0.5)
        }
    }

    private func font(_ preset: CaptionPreset) -> Font { .system(size: min(80, preset.fontSize) * scale, weight: fontWeight(for: preset), design: fontDesign(for: preset)) }
    private func spaceWidth(_ preset: CaptionPreset) -> Double { min(80, preset.fontSize) * scale * 0.28 }
    /// Black on light highlight colors, white on dark ones.
    static func readableText(on value: CaptionColor) -> Color {
        0.299 * value.red + 0.587 * value.green + 0.114 * value.blue > 0.6 ? .black : .white
    }
    private func fontWeight(for preset: CaptionPreset) -> Font.Weight { switch preset.fontWeight { case .regular: .regular; case .medium: .medium; case .semibold: .semibold; case .bold: .bold; case .heavy: .heavy } }
    private func fontDesign(for preset: CaptionPreset) -> Font.Design { switch preset.fontFamily { case "System Serif": .serif; case "System Rounded": .rounded; case "System Monospaced": .monospaced; default: .default } }
    /// Draws the outline as hard shadows on four sides, which reads as a stroke around each letter.
    private func outlined(_ text: some View, width: Double) -> some View {
        text.shadow(color: .black, radius: 0, x: width, y: 0).shadow(color: .black, radius: 0, x: -width, y: 0).shadow(color: .black, radius: 0, x: 0, y: width).shadow(color: .black, radius: 0, x: 0, y: -width)
    }
    private var previewAlignment: Alignment { switch preset.screenPosition { case .top: .top; case .center: .center; case .lowerThird, .bottom: .bottom } }
    private var lineAlignment: Alignment { switch preset.textAlignment { case .leading: .leading; case .center: .center; case .trailing: .trailing } }
    private var textAlignment: TextAlignment { switch preset.textAlignment { case .leading: .leading; case .center: .center; case .trailing: .trailing } }
    private func color(_ value: CaptionColor) -> Color { Color(red: value.red, green: value.green, blue: value.blue, opacity: value.alpha) }
}

/// Lays words out left to right, starting a new row when one is full, and aligns each row.
struct CaptionWordFlow: Layout {
    var alignment: CaptionTextAlignment
    var spacing: Double
    var lineSpacing: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * Double(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x: Double = switch alignment {
            case .leading: bounds.minX
            case .center: bounds.minX + (bounds.width - row.width) / 2
            case .trailing: bounds.maxX - row.width
            }
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: Double = 0; var height: Double = 0 }
    private func rows(for subviews: Subviews, width: Double) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let added = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if added > width && !current.indices.isEmpty { rows.append(current); current = Row() }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
