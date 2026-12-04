import Foundation
import StoreKit

/// StoreKit 2 paywall: monthly + yearly subscription unlocks everything.
/// For local testing, attach Configuration/Products.storekit to the Run
/// scheme in Xcode (Edit Scheme → Run → Options → StoreKit Configuration).
@MainActor
final class StoreManager: ObservableObject {
    static let productIDs = [
        "fables.premium.monthly", "fables.premium.yearly", "fables.premium.lifetime"
    ]
    static let monthlyID = "fables.premium.monthly"
    static let yearlyID = "fables.premium.yearly"
    static let lifetimeID = "fables.premium.lifetime"

    @Published private(set) var premium = false
    @Published private(set) var products: [Product] = []
    @Published var statusMessage: String?
    @Published private(set) var isPurchasing = false
    @Published private(set) var isRestoring = false
    @Published private(set) var drawerRestoreOutcome: PurchaseRestore.Outcome?
    @Published private(set) var justPurchased = false
    var allPlansShareable: Bool {
        products.count == Self.productIDs.count && products.allSatisfy(\.isFamilyShareable)
    }

    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                switch update {
                case .verified(let transaction):
                    await transaction.finish()
                    await self?.refreshEntitlements()
                case .unverified(_, let error):
                    print("StoreManager: unverified transaction update: \(error.localizedDescription)")
                }
            }
        }
        Task { await refreshEntitlements() }
    }

    deinit { updatesTask?.cancel() }

    private var productsTask: Task<Void, Never>?

    func loadProducts() async {
        // Single-flight with JOIN semantics: paywall appear + retry tap +
        // drawer metadata share one product query instead of racing over the
        // shared statusMessage (or silently no-op'ing mid-flight).
        if let inFlight = productsTask {
            await inFlight.value
            return
        }
        let task = Task { @MainActor in
            await self.runProductLoad()
        }
        productsTask = task
        await task.value
        productsTask = nil
    }

    private func runProductLoad() async {
        statusMessage = nil
        do {
            let fetched = try await Product.products(for: Self.productIDs)
            // Best value leads: yearly, then monthly, then lifetime.
            products = [Self.yearlyID, Self.monthlyID, Self.lifetimeID]
                .compactMap { id in fetched.first { $0.id == id } }
            if products.isEmpty {
                // An empty query without an error used to leave the paywall
                // on "loading" forever — surface it and offer a retry.
                statusMessage = L10n.t("paywall_unavailable")
            }
        } catch {
            statusMessage = L10n.t("paywall_load_failed") + ": \(error.localizedDescription)"
        }
    }

    func loadSharingMetadata() async {
        // Route through the single-flight product query: a parallel second
        // query used to be able to wipe products loaded by the other path.
        guard products.isEmpty else { return }
        await loadProducts()
    }

    func purchase(_ product: Product) async {
        guard !isPurchasing, !isRestoring else { return }
        isPurchasing = true
        statusMessage = nil
        defer { isPurchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    let wasPremium = premium
                    await transaction.finish()
                    await refreshEntitlements()
                    // Only celebrate an actual entitlement change — a repeat
                    // purchase by an already-premium user shows a stale banner.
                    if premium && !wasPremium { justPurchased = true }
                case .unverified(_, let error):
                    statusMessage = L10n.t("paywall_purchase_unverified") + " \(error.localizedDescription)"
                }
            case .userCancelled:
                break
            case .pending:
                statusMessage = L10n.t("paywall_purchase_pending")
            @unknown default:
                statusMessage = L10n.t("paywall_purchase_unexpected")
            }
        } catch {
            statusMessage = L10n.t("paywall_purchase_failed") + " \(error.localizedDescription)"
        }
    }

    func restore() async -> PurchaseRestore.Outcome? {
        guard !isRestoring, !isPurchasing else { return nil }
        isRestoring = true
        defer { isRestoring = false }
        return await PurchaseRestore.run(sync: { try await AppStore.sync() }, entitlement: {
            let result = await self.purchaseEntitlement()
            self.premium = result == .verified
            return result
        })
    }

    func restoreFromDrawer() async {
        if let outcome = await restore(), outcome != .cancelled {
            drawerRestoreOutcome = outcome
        }
    }

    func clearDrawerRestoreOutcome() { drawerRestoreOutcome = nil }

    func refreshEntitlements() async {
        premium = await purchaseEntitlement() == .verified
    }

    private func purchaseEntitlement() async -> PurchaseRestore.Entitlement {
        var hasUnverified = false
        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction) where Self.productIDs.contains(transaction.productID):
                return .verified
            case .unverified(let transaction, _) where Self.productIDs.contains(transaction.productID):
                hasUnverified = true
            default: break
            }
        }
        return hasUnverified ? .unverified : .none
    }

    /// Clears the post-purchase success banner — called when the paywall is
    /// presented again so the stale "You're all set" never lingers.
    func resetBanner() {
        justPurchased = false
    }

    // MARK: - Paywall copy helpers

    func planNote(for product: Product) -> String {
        switch product.id {
        case Self.yearlyID: L10n.t("paywall_year_note")
        case Self.lifetimeID: L10n.t("paywall_lifetime_note")
        default: L10n.t("paywall_month_note")
        }
    }

    func isBestValue(_ product: Product) -> Bool {
        product.id == Self.yearlyID
    }

    func isLifetime(_ product: Product) -> Bool {
        product.id == Self.lifetimeID
    }
}

extension PurchaseRestore.Outcome {
    @MainActor var message: String? {
        switch self {
        case .restored: L10n.t("restore_done")
        case .notFound: L10n.t("paywall_restore_none")
        case .failed: L10n.t("restore_failed")
        case .cancelled: nil
        }
    }
}
