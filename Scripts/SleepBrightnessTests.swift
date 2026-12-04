import Foundation

@main
struct SleepBrightnessTests {
    static func main() {
        let suite = "SleepBrightnessTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var brightness = 0.8
        var writes: [Double] = []
        func makeController() -> SleepBrightnessController {
            SleepBrightnessController(defaults: defaults, read: { brightness }, write: {
                brightness = $0
                writes.append($0)
            })
        }
        let controller = makeController()
        controller.recover()
        controller.update(enabled: false, active: true)
        precondition(writes.isEmpty, "Absent defaults must not turn the screen off")
        controller.update(enabled: true, active: true)
        precondition(abs(brightness - 0.24) < 0.001)
        controller.update(enabled: true, active: true)
        precondition(writes.count == 1, "Repeating the active state must not dim twice")
        controller.update(enabled: true, active: false)
        precondition(brightness == 0.8)
        controller.update(enabled: true, active: true)
        makeController().recover()
        precondition(brightness == 0.8, "Recover a dim left by a terminated process")
        controller.update(enabled: true, active: true)
        brightness = 0.52
        controller.update(enabled: false, active: true)
        precondition(brightness == 0.52, "Do not overwrite a system or user brightness change")
        brightness = 0.04
        controller.update(enabled: true, active: true)
        precondition(brightness == 0.04, "Sleep mode must never brighten a screen")
        print("6 sleep brightness regressions passed")
    }
}
