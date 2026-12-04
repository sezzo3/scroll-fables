import Combine
import Foundation
import UserNotifications

/// A repeating on-device notification; only a fresh parent approval can ask iOS for permission.
@MainActor
final class ReminderStore: ObservableObject {
    static let requestID = "com.sezginb.scrollfables.bedtimeReminder"

    struct Backend {
        let status: () async -> UNAuthorizationStatus
        let requestPermission: () async throws -> Bool
        let add: (UNNotificationRequest) async throws -> Void
        let remove: (String) -> Void

        static func system() -> Self {
            let center = UNUserNotificationCenter.current()
            return Self(status: { await center.notificationSettings().authorizationStatus },
                        requestPermission: { try await center.requestAuthorization(options: [.alert, .sound]) },
                        add: { try await center.add($0) },
                        remove: { center.removePendingNotificationRequests(withIdentifiers: [$0]) })
        }
    }

    private let defaults: UserDefaults
    private let backend: Backend
    private let message: () -> (title: String, body: String)
    private var worker: Task<Void, Never>?
    private var revision = 0
    private var canPrompt = false
    private var hour: Int
    private var minute: Int
    @Published private(set) var enabled: Bool
    @Published private(set) var permissionDenied = false
    @Published private(set) var schedulingFailed = false
    @Published var time: Date {
        didSet {
            let hm = Calendar.current.dateComponents([.hour, .minute], from: time)
            guard let h = hm.hour, let m = hm.minute, h != hour || m != minute else { return }
            hour = h
            minute = m
            defaults.set([hour, minute], forKey: "bedtimeReminderWallTime")
            if enabled { refresh() }
        }
    }

    init(defaults: UserDefaults = .standard, backend: Backend? = nil,
         message: (() -> (String, String))? = nil) {
        self.defaults = defaults
        self.backend = backend ?? .system()
        self.message = message ?? { (L10n.t("reminder_title"), L10n.t("reminder_body")) }
        enabled = defaults.bool(forKey: "bedtimeReminderEnabled")
        if let stored = defaults.array(forKey: "bedtimeReminderWallTime") as? [Int],
           stored.count == 2, (0...23).contains(stored[0]), (0...59).contains(stored[1]) {
            hour = stored[0]
            minute = stored[1]
        } else if let legacy = defaults.object(forKey: "bedtimeReminderTime") as? TimeInterval {
            let hm = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: legacy))
            hour = hm.hour ?? 19
            minute = hm.minute ?? 30
            defaults.set([hour, minute], forKey: "bedtimeReminderWallTime")
        } else {
            hour = 19
            minute = 30
        }
        time = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    func enableAfterParentApproval() {
        canPrompt = true
        setEnabled(true)
        refresh()
    }

    func disable() {
        canPrompt = false
        setEnabled(false)
        refresh()
    }

    func refresh() {
        revision += 1
        guard worker == nil else { return }
        worker = Task { [weak self] in await self?.reconcile() }
    }

    /// Useful for deterministic tests of races across asynchronous system calls.
    func finishPendingWork() async { await worker?.value }

    private func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "bedtimeReminderEnabled")
    }

    private func reconcile() async {
        defer { worker = nil }
        while true {
            let expected = revision
            let status = await backend.status()
            guard expected == revision else { continue }
            schedulingFailed = false
            permissionDenied = status == .denied
            if !enabled {
                backend.remove(Self.requestID)
                return
            }

            var authorised = status == .authorized || status == .provisional
            if status == .notDetermined, canPrompt {
                canPrompt = false
                authorised = (try? await backend.requestPermission()) ?? false
                guard expected == revision else { continue }
            }
            canPrompt = false
            guard authorised else {
                permissionDenied = true
                setEnabled(false)
                backend.remove(Self.requestID)
                return
            }

            let content = UNMutableNotificationContent()
            let copy = message()
            content.title = copy.title
            content.body = copy.body
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: minute, second: 0), repeats: true)
            let request = UNNotificationRequest(identifier: Self.requestID, content: content, trigger: trigger)
            do {
                try await backend.add(request)
            } catch {
                guard expected == revision else { continue }
                setEnabled(false)
                backend.remove(Self.requestID)
                schedulingFailed = true
            }
            guard expected == revision else { continue }
            return
        }
    }
}
