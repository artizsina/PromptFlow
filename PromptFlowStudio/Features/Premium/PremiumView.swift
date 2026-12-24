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

#if PREMIUM
/// Premium: what it does, the two plans with their prices, Subscribe, Restore, and the links Apple requires for subscriptions.
struct PremiumView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var chosenID = PremiumStore.yearlyID
    @State private var showingManage = false
    private var store: PremiumStore { environment.premium }
    private var chosen: Product? { store.products.first { $0.id == chosenID } ?? store.products.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "sparkles").font(.system(size: 52, weight: .semibold)).foregroundStyle(.yellow).padding(.top, 24)
                    Text("SelfiePrompt Premium").font(.title.bold())
                    VStack(alignment: .leading, spacing: 14) {
                        point("drop.halffull", "Save your videos without the “Made with SelfiePrompt” mark.")
                        point("arrow.triangle.2.circlepath", "Monthly or yearly. Cancel anytime in your Apple Account settings.")
                        point("iphone.and.arrow.forward", "Works on every device signed in to the same Apple Account.")
                    }
                    .frame(maxWidth: 420)
                    if store.isPremium {
                        Label("Premium is on. Thank you!", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(StudioTheme.success).padding(.top, 8)
                        Button("Manage Subscription") { showingManage = true }
                        Button("Done") { dismiss() }.buttonStyle(.borderedProminent).controlSize(.large)
                    } else {
                        plans
                        Button { if let chosen { Task { await store.purchase(chosen) } } } label: {
                            HStack {
                                if store.isBusy { ProgressView() }
                                Text("Subscribe")
                            }
                            .font(.headline).frame(maxWidth: 420, minHeight: 50)
                        }
                        .buttonStyle(.borderedProminent).disabled(store.isBusy || chosen == nil)
                        if let chosen {
                            Text("\(chosen.displayPrice) per \(chosen.periodName). Renews automatically until you cancel. Payment is charged to your Apple Account, and the subscription renews unless you cancel at least 24 hours before the end of the period.")
                                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                        }
                        Button("Restore Purchases") { Task { await store.restore() } }.disabled(store.isBusy)
                    }
                    if let message = store.message {
                        Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                    }
                    HStack(spacing: 20) {
                        Link("Terms of Use", destination: PremiumStore.termsOfUse)
                        Link("Privacy Policy", destination: SettingsView.privacyPolicy)
                    }
                    .font(.footnote).padding(.bottom, 24)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
            // Opened from the dark caption editor, which passes its dark colors on; the sheet paints its own background to match.
            .foregroundStyle(Color.primary)
            .background(.background)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task { store.message = nil; await store.load() }
            #if os(iOS)
            .manageSubscriptionsSheet(isPresented: $showingManage)
            #endif
        }
    }

    @ViewBuilder private var plans: some View {
        if store.products.isEmpty {
            Text("Plans are loading. If they do not show, check your connection.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        } else {
            VStack(spacing: 10) {
                ForEach(store.products, id: \.id) { product in
                    Button { chosenID = product.id } label: {
                        HStack {
                            Image(systemName: chosen?.id == product.id ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(product.id == PremiumStore.yearlyID ? "Yearly" : "Monthly").font(.headline)
                                Text("\(product.displayPrice) per \(product.periodName)").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .frame(maxWidth: 420)
                        .background(RoundedRectangle(cornerRadius: 14).strokeBorder(chosen?.id == product.id ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: 2))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen?.id == product.id ? .isSelected : [])
                }
            }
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
#endif
