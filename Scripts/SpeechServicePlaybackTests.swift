import AVFoundation
import Foundation

@main
struct SpeechServicePlaybackTests {
    @MainActor
    static func main() async throws {
        let suite = "SpeechServiceTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let bundlePath = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let bundle = Bundle(url: bundlePath)!
        defaults.set(12.3, forKey: "narrPos/ar/v1-row-pitcher")
        defaults.set(25.4, forKey: "narrPos/zh-Hans/v2-row-pitcher")
        defaults.set(31.5, forKey: "narrPos/zh-Hans/v2-crow-pitcher")
        let events = Events()
        let service = SpeechService(defaults: defaults, bundle: bundle, language: { events.language },
                                    startPlayer: { _ in true }, speakUtterance: { _, _ in })
        precondition(defaults.double(forKey: "narrPos/ar/v1-crow-pitcher") == 12.3)
        precondition(defaults.double(forKey: "narrPos/zh-Hans/v2-crow-pitcher") == 31.5)
        precondition(defaults.object(forKey: "narrPos/ar/v1-row-pitcher") == nil)
        precondition(defaults.object(forKey: "narrPos/zh-Hans/v2-row-pitcher") == nil)
        print("PASS Arabic/Chinese resume migration, preserving existing canonical value")

        let observer = NotificationCenter.default.addObserver(forName: SpeechService.narrationDidFinishNotification,
                                                             object: nil, queue: nil) { notification in
            MainActor.assumeIsolated { events.finished.append(notification.userInfo?["fableID"] as? String ?? "") }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let synth = AVSpeechSynthesizer()

        service.speak(fableID: "synthetic-tts", text: "The test story.")
        let utterance = service.currentUtterance!
        service.speechSynthesizer(synth, didFinish: utterance)
        await settle()
        precondition(events.finished == ["synthetic-tts"] && !service.isSpeaking)
        print("PASS system voice natural finish posts one completion")

        let id = "fox-grapes"
        let key = "narrPos/en/v1-\(id)"
        let legacyKey = "narrPos/v1-\(id)"
        defaults.set(3.0, forKey: legacyKey)
        service.speak(fableID: id, text: "Recorded test story.")
        let failed = service.player!
        precondition(failed.currentTime == 3.0 && defaults.object(forKey: legacyKey) == nil)
        print("PASS pre-localisation English resume offset migrates on playback")
        failed.currentTime = 0
        service.audioPlayerDidFinishPlaying(failed, successfully: false)
        await settle()
        precondition(events.finished == ["synthetic-tts"] && service.isSpeaking)
        precondition(service.player == nil && service.currentUtterance != nil)
        precondition(defaults.double(forKey: key) == 3.0)
        service.stop()
        print("PASS failed recording starts device speech without completing or erasing resume position")

        service.speak(fableID: id, text: "Recorded test story.")
        service.audioPlayerDecodeErrorDidOccur(service.player!, error: nil)
        await settle()
        precondition(events.finished == ["synthetic-tts"] && service.isSpeaking)
        precondition(service.player == nil && service.currentUtterance != nil)
        precondition(defaults.double(forKey: key) == 3.0)
        service.stop()
        precondition(service.musicPlayer == nil)
        print("PASS decode error starts device speech without completing the story")

        service.speak(fableID: id, text: "Recorded test story.")
        let interrupted = service.player!
        precondition(service.musicPlayer != nil, "Fixture music must be present")
        interrupted.currentTime = 5
        service.voiceKey = "v2"
        events.language = "de"
        service.handleInterruptionBegan()
        precondition(!service.isSpeaking && service.player == nil && service.musicPlayer == nil)
        precondition(defaults.double(forKey: key) == 5.0)
        precondition(defaults.object(forKey: "narrPos/de/v2-\(id)") == nil)
        service.speak(fableID: "new-tts", text: "Another test story.")
        service.audioPlayerDidFinishPlaying(interrupted, successfully: true)
        service.speechSynthesizer(synth, didCancel: utterance)
        await settle()
        precondition(events.finished == ["synthetic-tts"] && service.isSpeaking)
        service.stop()
        print("PASS interruption stops music, saves original key and invalidates stale callbacks")

        events.language = "en"
        service.voiceKey = "v1"
        service.speak(fableID: id, text: "Recorded test story.")
        service.audioPlayerDidFinishPlaying(service.player!, successfully: true)
        await settle()
        precondition(events.finished == ["synthetic-tts", id] && !service.isSpeaking)
        precondition(defaults.object(forKey: key) == nil)
        print("PASS successful recording completes and clears its resume position")
    }

    @MainActor
    static func settle() async {
        try? await Task.sleep(for: .milliseconds(20))
    }

    @MainActor
    private final class Events {
        var finished: [String] = []
        var language = "en"
    }
}
