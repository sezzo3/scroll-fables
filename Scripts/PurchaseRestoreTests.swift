import Foundation
import StoreKit

@main
struct PurchaseRestoreTests {
    @MainActor static func main() async {
        enum Failed: Error { case sync }
        var entitlementReads = 0
        let failure = await PurchaseRestore.run(sync: { throw Failed.sync }, entitlement: {
            entitlementReads += 1
            return .verified
        })
        precondition(failure == .failed && entitlementReads == 0, "A cached premium flag must not mask a sync error")
        let cancelled = await PurchaseRestore.run(sync: { throw StoreKitError.userCancelled }, entitlement: {
            entitlementReads += 1
            return .verified
        })
        precondition(cancelled == .cancelled && entitlementReads == 0)
        for (entitlement, expected): (PurchaseRestore.Entitlement, PurchaseRestore.Outcome) in [
            (.verified, .restored), (.none, .notFound), (.unverified, .failed)
        ] {
            let result = await PurchaseRestore.run(sync: {}, entitlement: { entitlement })
            precondition(result == expected)
        }
        print("5 purchase restore regressions passed")
    }
}
