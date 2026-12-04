import Foundation
import UserNotifications

@main
struct ReminderStoreTests {
    @MainActor final class Fake {
        var status: UNAuthorizationStatus = .notDetermined
        var permissionRequests = 0
        var pending: UNNotificationRequest?
        var adds = 0
        var inFlight: CheckedContinuation<Void, Never>?
        var pauseNextAdd = false

        var backend: ReminderStore.Backend {
            .init(status: { self.status }, requestPermission: {
                self.permissionRequests += 1
                self.status = .authorized
                return true
            }, add: { request in
                self.adds += 1
                if self.pauseNextAdd {
                    self.pauseNextAdd = false
                    await withCheckedContinuation { self.inFlight = $0 }
                }
                self.pending = request
            }, remove: { identifier in
                if self.pending?.identifier == identifier { self.pending = nil }
            })
        }

        func waitForPausedAdd() async {
            while inFlight == nil { await Task.yield() }
        }
        func finishAdd() {
            let continuation = inFlight
            inFlight = nil
            continuation?.resume()
        }
    }

    @MainActor static func main() async {
        let suite = "ReminderStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "bedtimeReminderEnabled")
        let fake = Fake()
        let store = ReminderStore(defaults: defaults, backend: fake.backend, message: { ("Title", "Story time") })
        store.refresh()
        await store.finishPendingWork()
        precondition(!store.enabled && fake.permissionRequests == 0 && fake.pending == nil, "Foreground refresh cannot request permission")

        fake.pauseNextAdd = true
        store.enableAfterParentApproval()
        await fake.waitForPausedAdd()
        store.disable()
        fake.finishAdd()
        await store.finishPendingWork()
        precondition(!store.enabled && fake.pending == nil && fake.permissionRequests == 1, "Disable must clear an in-flight add")

        fake.pauseNextAdd = true
        store.enableAfterParentApproval()
        await fake.waitForPausedAdd()
        store.disable()
        store.time = Calendar.current.date(bySettingHour: 20, minute: 45, second: 0, of: Date())!
        store.enableAfterParentApproval()
        fake.finishAdd()
        await store.finishPendingWork()
        let trigger = fake.pending?.trigger as? UNCalendarNotificationTrigger
        precondition(store.enabled && trigger?.dateComponents.hour == 20 && trigger?.dateComponents.minute == 45 && fake.permissionRequests == 1)

        fake.status = .denied
        store.refresh()
        await store.finishPendingWork()
        precondition(store.permissionDenied && !store.enabled && fake.pending == nil, "External revocation must clear the request")
        print("4 reminder permission and race regressions passed")
    }
}
