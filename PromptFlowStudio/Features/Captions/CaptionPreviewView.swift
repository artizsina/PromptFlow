import SwiftUI

struct CaptionPreviewView: View {
    let document: CaptionDocument
    let preset: CaptionPreset
    let playhead: TimeInterval
    /// Draws only the caption, with no dark card behind it, for laying over a playing video.
    var overVideo = false
    /// Caption sizes are set for a 390-point-wide frame; this scales them to the frame actually shown.
    var scale: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let renderer = CaptionRenderer()

    var body: some View {
        let state = renderer.render(document: document, at: playhead, preset: preset)
        if overVideo {
            if !state.lines.isEmpty {
                caption(state).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: previewAlignment)
                    .padding(.horizontal, 12 * scale).padding(.vertical, (preset.screenPosition == .lowerThird ? 60 : 20) * scale)
                    .allowsHitTesting(false)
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
        else { VStack(spacing: state.preset.lineSpacing) { ForEach(state.lines) { line in outlined(lineText(line, preset: state.preset), width: state.preset.outlineWidth).frame(maxWidth: .infinity, alignment: lineAlignment) } }.multilineTextAlignment(textAlignment).padding(.horizontal, 14 * scale).padding(.vertical, 10 * scale).background(color(state.preset.backgroundColor).opacity(state.preset.backgroundOpacity), in: RoundedRectangle(cornerRadius: state.preset.cornerRadius)) .shadow(color: .black.opacity(0.65), radius: state.preset.shadowRadius) }
    }

    private func lineText(_ line: RenderableCaptionLine, preset: CaptionPreset) -> Text {
        line.words.enumerated().reduce(Text("")) { partial, item in partial + Text(item.offset == 0 ? item.element.text : " \(item.element.text)").foregroundColor(item.element.isHighlighted || line.isHighlighted ? color(preset.highlightColor) : color(preset.textColor)) }
            .font(.system(size: min(64, preset.fontSize) * scale, weight: fontWeight(for: preset), design: fontDesign(for: preset))).tracking(preset.letterSpacing)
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
