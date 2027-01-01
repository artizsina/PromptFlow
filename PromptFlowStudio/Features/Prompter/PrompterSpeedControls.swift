import SwiftUI

/// Scroll speed steps shared by the prompter and the recorder.
enum PrompterSpeed {
    static let range: ClosedRange<Double> = 10...120
    /// One tap of − or +, or one key press, changes the speed by this much.
    static let step = 6.0
    static func faster(_ speed: Double) -> Double { min(range.upperBound, speed + step) }
    static func slower(_ speed: Double) -> Double { max(range.lowerBound, speed - step) }
}

/// − and + buttons around the speed slider, big enough to hit while recording.
struct SpeedStepper: View {
    @Binding var speed: Double
    var body: some View {
        HStack(spacing: 10) {
            Button { speed = PrompterSpeed.slower(speed) } label: { Image(systemName: "tortoise.fill").frame(width: 44, height: 44) }
                .buttonStyle(.plain).background(.white.opacity(0.16), in: Circle())
                .disabled(speed <= PrompterSpeed.range.lowerBound).accessibilityLabel("Slower")
            Slider(value: $speed, in: PrompterSpeed.range).accessibilityLabel("Scroll speed")
            Button { speed = PrompterSpeed.faster(speed) } label: { Image(systemName: "hare.fill").frame(width: 44, height: 44) }
                .buttonStyle(.plain).background(.white.opacity(0.16), in: Circle())
                .disabled(speed >= PrompterSpeed.range.upperBound).accessibilityLabel("Faster")
            Text("\(Int(speed))").font(.callout.monospacedDigit()).frame(minWidth: 30).accessibilityHidden(true)
        }
    }
}

/// Keys from a Bluetooth teleprompter remote or keyboard: up arrow or Page Up is faster,
/// down arrow or Page Down is slower, and the space bar pauses or scrolls.
struct PrompterKeys: ViewModifier {
    @Binding var speed: Double
    let toggle: () -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onAppear { focused = true }
            .onKeyPress(keys: [.upArrow, .pageUp]) { _ in speed = PrompterSpeed.faster(speed); return .handled }
            .onKeyPress(keys: [.downArrow, .pageDown]) { _ in speed = PrompterSpeed.slower(speed); return .handled }
            .onKeyPress(.space) { toggle(); return .handled }
    }
}

extension View {
    func prompterKeys(speed: Binding<Double>, toggle: @escaping () -> Void) -> some View { modifier(PrompterKeys(speed: speed, toggle: toggle)) }
}
