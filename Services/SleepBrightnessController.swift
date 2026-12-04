import Foundation

/// Owns only the dim applied by Sleep Mode, independently of landing/feed views.
final class SleepBrightnessController {
    private let defaults: UserDefaults
    private let read: () -> Double
    private let write: (Double) -> Void
    private var sessionStarted = false
    private let journalKey = "sleepModeBrightnessLease"
    private let legacyKey = "sleepModeSavedBrightness"

    init(defaults: UserDefaults, read: @escaping () -> Double, write: @escaping (Double) -> Void) {
        self.defaults = defaults
        self.read = read
        self.write = write
    }

    func recover() {
        if defaults.object(forKey: journalKey) != nil {
            restoreIfOwned()
        } else if let saved = defaults.object(forKey: legacyKey) as? Double,
                  (0.0...1.0).contains(saved) {
            // Older releases saved only the original; infer the one dim they
            // would have applied, and otherwise leave system brightness alone.
            if matches(read(), dimmed(saved)) { write(saved) }
        }
        defaults.removeObject(forKey: legacyKey)
        sessionStarted = false
    }

    func update(enabled: Bool, active: Bool) {
        guard enabled && active else {
            restoreIfOwned()
            sessionStarted = false
            return
        }
        guard !sessionStarted else { return }
        sessionStarted = true
        let original = read()
        let target = dimmed(original)
        guard target < original else { return }
        defaults.set([original, target], forKey: journalKey)
        write(target)
    }

    private func restoreIfOwned() {
        if let journal = defaults.array(forKey: journalKey) as? [Double],
           journal.count == 2, (0.0...1.0).contains(journal[0]),
           journal[1] == dimmed(journal[0]), matches(read(), journal[1]) {
            write(journal[0])
        }
        defaults.removeObject(forKey: journalKey)
    }

    private func dimmed(_ brightness: Double) -> Double {
        min(brightness, max(0.10, brightness * 0.3))
    }

    private func matches(_ actual: Double, _ target: Double) -> Bool {
        abs(actual - target) < 0.005
    }
}
