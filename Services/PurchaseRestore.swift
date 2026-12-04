import StoreKit

/// A successful sync and a verified entitlement are both required to claim a restore.
@MainActor
enum PurchaseRestore {
    enum Entitlement { case verified, none, unverified }
    enum Outcome { case restored, notFound, cancelled, failed }

    static func run(sync: () async throws -> Void, entitlement: () async -> Entitlement) async -> Outcome {
        do {
            try await sync()
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed
        }
        switch await entitlement() {
        case .verified: return .restored
        case .none: return .notFound
        case .unverified: return .failed
        }
    }
}
