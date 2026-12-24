import Foundation
import Observation
#if PREMIUM
import StoreKit

// Premium is built only when the PREMIUM build setting is on (Swift Active Compilation Conditions).
// Version 1.0 launches free without it: the purchase code below is left out of the app entirely,
// and every saved video carries the watermark. Add PREMIUM to bring Premium back in an update.

/// SelfiePrompt Premium: an auto-renewing subscription, monthly or yearly, that removes the watermark from saved videos.
/// The App Store handles the payment and renewals; the app only asks StoreKit whether this Apple Account has an active subscription.
@MainActor @Observable final class PremiumStore {
    static let isOffered = true
    static let monthlyID = "com.promptflowstudio.app.premium.monthly"
    static let yearlyID = "com.promptflowstudio.app.premium.yearly"
    static let productIDs = [yearlyID, monthlyID]
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let ownedKey = "premiumOwned"

    /// True while this Apple Account has an active Premium subscription. Remembered between launches so the watermark does not flash back while StoreKit answers.
    private(set) var isPremium: Bool
    /// The plans, yearly first.
    private(set) var products: [Product] = []
    private(set) var isBusy = false
    /// A short problem to show, such as a failed purchase or an empty restore.
    var message: String?
    private var updates: Task<Void, Never>?

    init() {
        isPremium = UserDefaults.standard.bool(forKey: Self.ownedKey)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "ScreenshotPremium") { isPremium = true }
        #endif
        // Renewals, expiries, refunds, Ask to Buy and purchases on other devices arrive here.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case let .verified(transaction) = result { await transaction.finish() }
                await self?.refreshOwnership()
            }
        }
        Task { await load() }
    }

    /// Fetches the plans and their prices, and checks the subscription.
    func load() async {
        if products.isEmpty, let found = try? await Product.products(for: Self.productIDs) {
            products = found.sorted { Self.productIDs.firstIndex(of: $0.id) ?? 0 < Self.productIDs.firstIndex(of: $1.id) ?? 0 }
        }
        await refreshOwnership()
    }

    func refreshOwnership() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case let .verified(transaction) = result, Self.productIDs.contains(transaction.productID), transaction.revocationDate == nil {
                if let expiry = transaction.expirationDate, expiry < .now { continue }
                owned = true
            }
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "ScreenshotPremium") { owned = true }
        #endif
        setOwned(owned)
    }

    func purchase(_ product: Product) async {
        message = nil
        isBusy = true; defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case let .success(.verified(transaction)):
                await transaction.finish()
                setOwned(true)
            case .success(.unverified):
                message = "The App Store could not confirm this purchase. Try Restore Purchases."
            case .pending:
                message = "Your purchase is waiting for approval. Premium turns on as soon as it is approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch { message = error.localizedDescription }
    }

    /// Asks the App Store for subscriptions bought with this Apple Account, on this or another device.
    func restore() async {
        message = nil
        isBusy = true; defer { isBusy = false }
        do { try await AppStore.sync() } catch {
            if (error as? StoreKitError).map({ if case .userCancelled = $0 { true } else { false } }) != true { message = error.localizedDescription }
        }
        await refreshOwnership()
        if !isPremium && message == nil { message = "No active Premium subscription was found for this Apple Account." }
    }

    private func setOwned(_ owned: Bool) {
        isPremium = owned
        UserDefaults.standard.set(owned, forKey: Self.ownedKey)
    }
}

extension Product {
    /// "month" or "year", for the price line.
    var periodName: String {
        guard let period = subscription?.subscriptionPeriod else { return "" }
        let unit = switch period.unit { case .day: "day"; case .week: "week"; case .month: "month"; case .year: "year"; @unknown default: "period" }
        return period.value == 1 ? unit : "\(period.value) \(unit)s"
    }
}

#else

/// Version 1.0 has no purchases: Premium is left out of the build, so nobody is Premium and every saved video carries the watermark.
@MainActor @Observable final class PremiumStore {
    static let isOffered = false
    let isPremium = false
}

#endif
