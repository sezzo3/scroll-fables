import Foundation
import AVFoundation

/// Plays bundled narration offline, with the device's speech voice as fallback.
@MainActor
final class SpeechService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    /// Posted only on a natural, successful finish, for either speech engine.
    static let narrationDidFinishNotification = Notification.Name("narrationDidFinish")

    @Published private(set) var isSpeaking = false
    @Published var voiceKey: String {
        didSet { defaults.set(voiceKey, forKey: "narrationVoice") }
    }

    private let defaults: UserDefaults
    private let bundle: Bundle
    private let language: @MainActor () -> String
    private let startPlayer: (AVAudioPlayer) -> Bool
    private let speakUtterance: (AVSpeechSynthesizer, AVSpeechUtterance) -> Void
    private let synthesizer = AVSpeechSynthesizer()
    private(set) var player: AVAudioPlayer?
    private(set) var currentUtterance: AVSpeechUtterance?
    private(set) var musicPlayer: AVAudioPlayer?
    private var active: Playback?
    var activeFableID: String? { active?.fableID }

    private struct Playback {
        let fableID: String
        let text: String
        let language: String
        // Only a bundled recording has a persisted offset. Its language and
        // voice are fixed at start, even if app settings later change.
        let positionKey: String?
    }

    init(defaults: UserDefaults = .standard, bundle: Bundle = .main,
         language: @escaping @MainActor () -> String = { L10n.shared.language },
         startPlayer: @escaping (AVAudioPlayer) -> Bool = { $0.play() },
         speakUtterance: @escaping (AVSpeechSynthesizer, AVSpeechUtterance) -> Void = { $0.speak($1) }) {
        self.defaults = defaults
        self.bundle = bundle
        self.language = language
        self.startPlayer = startPlayer
        self.speakUtterance = speakUtterance
        let saved = defaults.string(forKey: "narrationVoice") ?? "v1"
        voiceKey = ["v1", "v2"].contains(saved) ? saved : "v1"
        super.init()
        synthesizer.delegate = self
        migrateLegacyNarrationPositions()
        #if os(iOS)
        // Narration must remain audible with the Ring/Silent switch set to silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance()
        )
        #endif
    }

    private func migrateLegacyNarrationPositions() {
        for lang in ["ar", "zh-Hans"] {
            for voice in ["v1", "v2"] {
                let oldKey = positionKey(lang: lang, voice: voice, id: "row-pitcher")
                let newKey = positionKey(lang: lang, voice: voice, id: "crow-pitcher")
                migratePosition(from: oldKey, to: newKey)
            }
        }
    }

    private func migratePosition(from oldKey: String, to newKey: String) {
        guard let old = defaults.object(forKey: oldKey) else { return }
        if defaults.object(forKey: newKey) == nil { defaults.set(old, forKey: newKey) }
        defaults.removeObject(forKey: oldKey)
    }

    #if os(iOS)
    @objc private func handleInterruption(_ notification: Notification) {
        guard let kind = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              kind == AVAudioSession.InterruptionType.began.rawValue else { return }
        // AVAudioSession delivers this on the main thread. Handle it in the
        // same turn; a queued stop could cancel a later playback instead.
        handleInterruptionBegan()
    }
    #endif

    func handleInterruptionBegan() {
        // No automatic resume: the family explicitly restarts read-aloud.
        stop()
    }

    func speak(fableID: String, text: String) {
        if active?.fableID == fableID {
            stop()
            return
        }
        stop()
        let lang = language()
        let voice = voiceKey
        if let recording = bundledRecording(fableID: fableID, language: lang, voice: voice),
           let narr = try? AVAudioPlayer(contentsOf: recording.url) {
            let key = positionKey(lang: recording.language, voice: voice, id: fableID)
            if recording.language == "en" {
                migratePosition(from: "narrPos/\(voice)-\(fableID)", to: key)
            }
            let saved = defaults.double(forKey: key)
            if saved > 2, saved < narr.duration - 2 { narr.currentTime = saved }
            narr.delegate = self
            active = Playback(fableID: fableID, text: text, language: lang, positionKey: key)
            player = narr
            isSpeaking = true
            if startPlayer(narr) {
                startBackgroundMusic(fableID: fableID)
                return
            }
            resetPlayback()
        }
        startDeviceSpeech(fableID: fableID, text: text, language: lang)
    }

    private func startDeviceSpeech(fableID: String, text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.38
        let locale = ["en": "en-GB", "de": "de-DE", "fr": "fr-FR", "it": "it-IT",
                      "es": "es-ES", "zh-Hans": "zh-CN", "ar": "ar-SA"][language] ?? "en-GB"
        utterance.voice = AVSpeechSynthesisVoice(language: locale)
        active = Playback(fableID: fableID, text: text, language: language, positionKey: nil)
        currentUtterance = utterance
        isSpeaking = true
        startBackgroundMusic(fableID: fableID)
        speakUtterance(synthesizer, utterance)
    }

    private func bundledRecording(fableID: String, language: String, voice: String) -> (url: URL, language: String)? {
        let name = "\(voice)-\(fableID)"
        if language != "en", let url = bundle.url(forResource: name, withExtension: "mp3", subdirectory: "narration/\(language)") {
            return (url, language)
        }
        guard let english = bundle.url(forResource: name, withExtension: "mp3", subdirectory: "narration")
                ?? bundle.url(forResource: name, withExtension: "mp3") else { return nil }
        return (english, "en")
    }

    private func positionKey(lang: String, voice: String, id: String) -> String {
        "narrPos/\(lang)/\(voice)-\(id)"
    }

    private func startBackgroundMusic(fableID: String) {
        guard let url = bundle.url(forResource: fableID, withExtension: "mp3", subdirectory: "music")
                    ?? bundle.url(forResource: fableID, withExtension: "mp3"),
              let music = try? AVAudioPlayer(contentsOf: url) else { return }
        music.numberOfLoops = -1
        music.volume = 0.12
        if startPlayer(music) { musicPlayer = music }
    }

    func stop() {
        savePosition()
        resetPlayback()
    }

    /// A failed player may report zero or its duration. Preserve the last valid
    /// position in that case; clear it only after a successful natural finish.
    func savePosition() {
        guard let player, let key = active?.positionKey else { return }
        let position = player.currentTime
        if position > 2, position < player.duration - 2 { defaults.set(position, forKey: key) }
    }

    private func resetPlayback() {
        let oldPlayer = player
        let oldMusic = musicPlayer
        let wasSpeakingText = currentUtterance != nil
        // Invalidate identities before stopping either AVFoundation engine.
        player = nil
        musicPlayer = nil
        currentUtterance = nil
        active = nil
        oldPlayer?.stop()
        oldMusic?.stop()
        if wasSpeakingText { synthesizer.stopSpeaking(at: .immediate) }
        isSpeaking = false
    }

    private func finishPlayback() {
        guard let playback = active else { return }
        if let key = playback.positionKey { defaults.removeObject(forKey: key) }
        // Observers can synchronously start the next story; finish cleanup first.
        resetPlayback()
        NotificationCenter.default.post(name: Self.narrationDidFinishNotification,
                                        object: self, userInfo: ["fableID": playback.fableID])
    }

    private func fallbackAfterRecordingFailure() {
        guard let playback = active else { return }
        stop() // preserve the recording's resume offset; no completion is posted
        startDeviceSpeech(fableID: playback.fableID, text: playback.text, language: playback.language)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, player === self.player else { return }
            if flag { self.finishPlayback() } else { self.fallbackAfterRecordingFailure() }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, player === self.player else { return }
            self.fallbackAfterRecordingFailure()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, utterance === self.currentUtterance else { return }
            self.finishPlayback()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, utterance === self.currentUtterance else { return }
            self.resetPlayback()
        }
    }
}
