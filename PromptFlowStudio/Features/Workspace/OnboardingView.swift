import SwiftUI

struct OnboardingView: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private let pages = [
        OnboardingPage(icon: "text.viewfinder", eyebrow: "WELCOME TO", title: "Your words, perfectly paced.", message: "Write, rehearse, and present from one focused native workspace."),
        OnboardingPage(icon: "rectangle.split.3x1", eyebrow: "ONE WORKSPACE", title: "From first draft to stage.", message: "Projects, scripts, presets, and prompting controls stay organized and close at hand."),
        OnboardingPage(icon: "play.display", eyebrow: "READY WHEN YOU ARE", title: "Present with confidence.", message: "Tune pace and type size, mirror your prompt, then stay focused on your audience.")
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack { Label("PromptFlow Studio", systemImage: "waveform.path.ecg.rectangle").font(StudioType.cardTitle); Spacer(); Button("Skip", action: finish).buttonStyle(.plain).foregroundStyle(.secondary) }.padding(24)
            Spacer()
            let item = pages[page]
            VStack(spacing: 22) {
                Image(systemName: item.icon).font(.system(size: 52, weight: .light)).foregroundStyle(.tint).frame(width: 104, height: 104).background(StudioTheme.selection, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                VStack(spacing: 10) { Text(item.eyebrow).font(StudioType.metadata).tracking(1.6).foregroundStyle(.secondary); Text(item.title).font(StudioType.pageTitle).multilineTextAlignment(.center); Text(item.message).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 560) }
            }.id(page).transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            Spacer()
            VStack(spacing: 20) {
                HStack(spacing: 8) { ForEach(pages.indices, id: \.self) { index in Capsule().fill(index == page ? Color.accentColor : Color.secondary.opacity(0.25)).frame(width: index == page ? 24 : 8, height: 8).accessibilityHidden(true) } }
                Button { if page == pages.count - 1 { finish() } else { withAnimation(reduceMotion ? nil : .snappy(duration: 0.35)) { page += 1 } } } label: { Text(page == pages.count - 1 ? "Open Studio" : "Continue").frame(maxWidth: 320).frame(minHeight: 46) }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }.padding(32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudioTheme.canvas)
    }
}

private struct OnboardingPage { let icon: String; let eyebrow: String; let title: String; let message: String }
