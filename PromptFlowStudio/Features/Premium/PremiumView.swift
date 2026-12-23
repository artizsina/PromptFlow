import StoreKit
import SwiftUI

/// The small "Made with SelfiePrompt" mark free users' saved videos carry, drawn the same on the preview and in the file.
struct Watermark: View {
    /// Sizes are set for a 390-point-wide frame, like the captions.
    var scale: Double = 1
    var body: some View {
        HStack(spacing: 5 * scale) {
            Image(systemName: "text.viewfinder").font(.system(size: 12 * scale, weight: .bold))
            Text("Made with SelfiePrompt").font(.system(size: 12 * scale, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 9 * scale).padding(.vertical, 5 * scale)
        .background(.black.opacity(0.35), in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 2 * scale)
    }

    /// Where the mark sits in a frame: the bottom right corner, under the captions.
    static func placed(in size: CGSize) -> some View {
        let scale = size.width / CaptionBurnInService.referenceWidth
        return Watermark(scale: scale)
            .padding(.bottom, 14 * scale).padding(.trailing, 12 * scale)
            .frame(width: size.width, height: size.height, alignment: .bottomTrailing)
    }
}

/// Premium: what it does, its price, Buy and Restore.
struct PremiumView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    private var store: PremiumStore { environment.premium }

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer(minLength: 0)
                Image(systemName: "sparkles").font(.system(size: 52, weight: .semibold)).foregroundStyle(.yellow)
                Text("SelfiePrompt Premium").font(.title.bold())
                VStack(alignment: .leading, spacing: 14) {
                    point("drop.halffull", "Save your videos without the “Made with SelfiePrompt” mark.")
                    point("checkmark.seal", "Pay once. No subscription.")
                    point("iphone.and.arrow.forward", "Yours on every device signed in to the same Apple Account.")
                }
                .frame(maxWidth: 420)
                Spacer(minLength: 0)
                if store.isPremium {
                    Label("Premium is on. Thank you!", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(StudioTheme.success)
                    Button("Done") { dismiss() }.buttonStyle(.borderedProminent).controlSize(.large)
                } else {
                    Button { Task { await store.purchase() } } label: {
                        HStack {
                            if store.isBusy { ProgressView() }
                            Text(store.product.map { "Remove Watermark · \($0.displayPrice)" } ?? "Remove Watermark")
                        }
                        .font(.headline).frame(maxWidth: 420, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent).disabled(store.isBusy)
                    Button("Restore Purchase") { Task { await store.restore() } }.disabled(store.isBusy)
                }
                if let message = store.message {
                    Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            // Opened from the dark caption editor, which passes its dark colors on; the sheet paints its own background to match.
            .foregroundStyle(Color.primary)
            .frame(maxHeight: .infinity)
            .background(.background)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task { store.message = nil; await store.load() }
        }
    }

    private func point(_ systemImage: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: systemImage).frame(width: 26).foregroundStyle(.tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.body)
    }
}
