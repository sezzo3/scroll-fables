import Foundation

/// App-lifetime owner of the bedtime timers. Lives above the feed view so a
/// language switch (which rebuilds FeedView via `.id(l10n.language)`) can
/// never orphan a running minutes-timer (audit M3), and the bedtime sheet
/// shares the same state as the feed (audit M4).
@MainActor
final class SleepTimerStore: ObservableObject {
    private weak var speech: SpeechService?
    private var timer: Timer?

    /// How many stories may still play (0 = no limit).
    @Published var storiesLeft = 0
    @Published private(set) var storiesPlayed = 0
    /// Minutes-based sleep timer (0 = off).
    @Published var minutesLeft = 0

    init(speech: SpeechService) {
        self.speech = speech
    }

    /// Arm the story-count timer AND reset the played counter (audit M4).
    func armStories(_ n: Int) {
        storiesLeft = n
        storiesPlayed = 0
    }

    /// A narration finished. Returns true when the timer is now done.
    @discardableResult
    func storyFinished() -> Bool {
        storiesPlayed += 1
        if storiesLeft > 0 && storiesPlayed >= storiesLeft {
            storiesLeft = 0
            storiesPlayed = 0
            return true
        }
        return false
    }

    /// Minutes-based sleep timer: stop narration after N minutes.
    func armMinutes(_ n: Int) {
        timer?.invalidate()
        timer = nil
        minutesLeft = n
        guard n > 0 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(n * 60), repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.speech?.stop()
                self?.minutesLeft = 0
            }
        }
    }

}
