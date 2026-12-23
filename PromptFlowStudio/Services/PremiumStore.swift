import Foundation
import Observation
import StoreKit

/// SelfiePrompt Premium: a one-time purchase that removes the watermark from saved videos.
/// The App Store handles the payment; the app only asks StoreKit whether this Apple Account owns it.
@MainActor @Observable final class PremiumStore {
    static let productID = "com.promptflowstudio.app.premium"
    private static let ownedKey = "premiumOwned"

    /// True once this Apple Account owns Premium. Remembered between launches so the watermark does not flash back while StoreKit answers.
    private(set) var isPremium: Bool
    private(set) var product: Product?
    private(set) var isBusy = false
    /// A short problem to show, such as a failed purchase or an empty restore.
    var message: String?
    private var updates: Task<Void, Never>?

    init() {
        isPremium = UserDefaults.standard.bool(forKey: Self.ownedKey)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "ScreenshotPremium") { isPremium = true }
        #endif
        // Purchases finished outside the app (Ask to Buy, another device, a refund) arrive here.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case let .verified(transaction) = result { await transaction.finish() }
                await self?.refreshOwnership()
            }
        }
        Task { await load() }
    }

    /// Fetches the price and checks ownership.
    func load() async {
        if product == nil { product = try? await Product.products(for: [Self.productID]).first }
        await refreshOwnership()
    }

    func refreshOwnership() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case let .verified(transaction) = result, transaction.productID == Self.productID, transaction.revocationDate == nil { owned = true }
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "ScreenshotPremium") { owned = true }
        #endif
        setOwned(owned)
    }

    func purchase() async {
        message = nil
        if product == nil { await load() }
        guard let product else { message = "Premium is not available right now. Check your connection and try again."; return }
        isBusy = true; defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case let .success(.verified(transaction)):
                await transaction.finish()
                setOwned(true)
            case .success(.unverified):
                message = "The App Store could not confirm this purchase. Try Restore Purchase."
            case .pending:
                message = "Your purchase is waiting for approval. Premium turns on as soon as it is approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch { message = error.localizedDescription }
    }

    /// Asks the App Store for purchases made with this Apple Account, on this or another device.
    func restore() async {
        message = nil
        isBusy = true; defer { isBusy = false }
        do { try await AppStore.sync() } catch {
            // Cancelling the sign-in is not a problem worth reporting.
            if (error as? StoreKitError).map({ if case .userCancelled = $0 { true } else { false } }) != true { message = error.localizedDescription }
        }
        await refreshOwnership()
        if !isPremium && message == nil { message = "No Premium purchase was found for this Apple Account." }
    }

    private func setOwned(_ owned: Bool) {
        isPremium = owned
        UserDefaults.standard.set(owned, forKey: Self.ownedKey)
    }
}
