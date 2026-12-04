import SwiftUI
import UIKit

@main
struct ScrollFablesApp: App {
    @StateObject private var store = StoreManager()
    @StateObject private var fables = FableStore()
    @StateObject private var speech = SpeechService()
    @StateObject private var l10n = L10n.shared
    @StateObject private var badgeStore = BadgeStore()
    @StateObject private var reminders = ReminderStore()
    @State private var cloud = CloudContentService()
    @StateObject private var timerStore: SleepTimerStore
    @AppStorage("sleepModeEnabled") private var sleepMode = false
    @State private var brightnessRecovered = false
    @State private var brightness = SleepBrightnessController(
        defaults: .standard,
        read: { Double(UIScreen.main.brightness) },
        write: { UIScreen.main.brightness = CGFloat($0) }
    )

    init() {
        let speech = SpeechService()
        _speech = StateObject(wrappedValue: speech)
        // Audit M3: the minutes timer lives app-level so a language switch
        // (which rebuilds FeedView) can't orphan it.
        _timerStore = StateObject(wrappedValue: SleepTimerStore(speech: speech))
    }
    // @ObservedObject would be wrong here: StateObject keeps the singleton
    // alive across view re-creation; the shared instance is app-lifetime.
    @Environment(\.scenePhase) private var scenePhase
    /// The landing page shows at every launch; entering the stories hides it.
    @State private var showFeed = false

    private struct CatalogueRequest: Equatable {
        let language: String
        let active: Bool
    }

    var body: some Scene {
        WindowGroup {
            let request = CatalogueRequest(language: l10n.language, active: scenePhase == .active)
            Group {
                if fables.language != request.language {
                    ProgressView()
                } else if showFeed {
                    FeedView()
                        .id(l10n.language) // full reset when the language changes
                } else {
                    LandingView(onEnter: { withAnimation { showFeed = true } })
                }
            }
            .environmentObject(store)
            .environmentObject(fables)
            .environmentObject(speech)
            .environmentObject(l10n)
            .environmentObject(badgeStore)
            .environmentObject(reminders)
            .environmentObject(timerStore)
            .preferredColorScheme(.dark)
            .alert(L10n.t("menu_restore"), isPresented: Binding(
                get: { store.drawerRestoreOutcome != nil },
                set: { if !$0 { store.clearDrawerRestoreOutcome() } }
            )) {
                Button(L10n.t("done"), role: .cancel) { store.clearDrawerRestoreOutcome() }
            } message: {
                Text(store.drawerRestoreOutcome?.message ?? "")
            }
            .task(id: request) {
                guard !Task.isCancelled, request.language == l10n.language else { return }
                if fables.language != request.language {
                    fables.activate(language: request.language, cloud: cloud.cached(language: request.language))
                }
                guard request.active, let snapshot = await cloud.fetch(language: request.language),
                      !Task.isCancelled, request.language == l10n.language else { return }
                cloud.cache(snapshot, language: request.language)
                fables.applyCloudSnapshot(snapshot, language: request.language)
            }
            .onAppear {
                if !brightnessRecovered {
                    brightness.recover()
                    brightnessRecovered = true
                    reminders.refresh()
                }
                brightness.update(enabled: sleepMode, active: scenePhase == .active)
            }
            .onChange(of: sleepMode) { _, enabled in
                brightness.update(enabled: enabled, active: scenePhase == .active)
            }
            .onChange(of: l10n.language) { _, _ in
                speech.stop()
                reminders.refresh()
            }
            .onChange(of: store.premium) { _, premium in
                guard let id = speech.activeFableID else { return }
                if !fables.fables.contains(where: { $0.id == id && fables.isUnlocked($0, premium: premium) }) {
                    speech.stop()
                }
            }
            .onChange(of: fables.fables) { previous, current in
                guard let id = speech.activeFableID,
                      previous.first(where: { $0.id == id }) != current.first(where: { $0.id == id }) else { return }
                speech.stop()
            }
            .onChange(of: scenePhase) { _, phase in
                brightness.update(enabled: sleepMode, active: phase == .active)
                // Audio keeps playing with the screen locked; refresh access
                // on return in case expiry/refund happened in the background.
                if phase == .active {
                    reminders.refresh()
                    Task { await store.refreshEntitlements() }
                }
            }
        }
    }
}
