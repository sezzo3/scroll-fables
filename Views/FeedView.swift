import SwiftUI

struct FeedView: View {
    @EnvironmentObject private var fables: FableStore
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var speech: SpeechService

    @State private var selectedFableID: String?
    @State private var completedCurrentVisit = false
    private var index: Int {
        selectedFableID.flatMap { id in fables.fables.firstIndex { $0.id == id } } ?? 0
    }
    @State private var dragOffset: CGFloat = 0
    @State private var studyFable: Fable?
    @State private var showPaywall = false
    @State private var pendingPaywall = false
    @State private var showLibrary = false
    @State private var pendingPaywallFromLibrary = false

    // MARK: Menu drawer + approved sleep features
    @State private var showMenu = false
    @State private var showHelp = false
    @State private var showAbout = false
    @State private var showPolicy: PolicyKind?
    @State private var showBedtimeSheet = false
    /// Parental-gate target: paywall or a gated external link (audit H3).
    @State private var gateRequest: ParentDestination?
    @AppStorage("sleepModeEnabled") private var sleepMode = false

    @EnvironmentObject private var badgeStore: BadgeStore
    @EnvironmentObject private var timerStore: SleepTimerStore

    @State private var resumeHint = false
    /// Resumes the feed on the story the family last read.
    @AppStorage("lastFableID") private var lastFableID = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if fables.isLoaded {
                    cards(height: geo.size.height)
                    hints
                } else if let error = fables.loadError {
                    Text(error)
                        .foregroundStyle(.red)
                        .padding()
                } else {
                    ProgressView()
                }
                if sleepMode {
                    // Sleep Mode: dim everything; audio keeps playing.
                    Color.black.opacity(0.55)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                edgeSwipeToOpenMenu
                if showMenu {
                    menuDrawer
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { resumeWhereLeftOff() }
        .onChange(of: fables.isLoaded) { _, loaded in
            if loaded { resumeWhereLeftOff() }
        }
        .onChange(of: fables.fables) { _, catalogue in
            if let selectedFableID, !catalogue.contains(where: { $0.id == selectedFableID }) {
                if let first = fables.fables.first { select(first) }
            }
            if let studyFable, !catalogue.contains(where: { $0.id == studyFable.id }) {
                self.studyFable = nil
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { speech.savePosition() }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: SpeechService.narrationDidFinishNotification
        )) { note in
            handleNarrationFinish(finishedID: note.userInfo?["fableID"] as? String)
        }
        .sheet(item: $studyFable, onDismiss: {
            // Present the paywall only after the study sheet has fully
            // dismissed — two simultaneous sheets on one view is a SwiftUI
            // race and the paywall would silently never appear. The gate
            // comes first (Guideline 1.3), so: sheet → gate → paywall.
            if pendingPaywall {
                pendingPaywall = false
                gateRequest = .paywall
            }
        }) { fable in
            CurrentFableStudy(fableID: fable.id) {
                pendingPaywall = true
                studyFable = nil
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .sheet(isPresented: $showLibrary, onDismiss: {
            // Locked story chosen from the list → parental gate first, then
            // the paywall once the gate sheet has fully dismissed (same defer
            // pattern as the study sheet above).
            if pendingPaywallFromLibrary {
                pendingPaywallFromLibrary = false
                gateRequest = .paywall
            }
        }) {
            LibraryView { fable in
                if isLocked(fable) {
                    pendingPaywallFromLibrary = true
                    return
                }
                // Jump straight to the chosen story.
                if let current = fables.fables.first(where: { $0.id == fable.id }) {
                    speech.stop()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        select(current)
                    }
                }
            }
        }
        .sheet(isPresented: $showHelp) { HelpSupportView() }
        .sheet(isPresented: $showAbout) { AboutView() }
        .sheet(item: $showPolicy) { PolicyReaderView(kind: $0) }
        .sheet(isPresented: $showBedtimeSheet) { BedtimeSheetView() }
        .parentGate($gateRequest, onPaywall: { showPaywall = true })
    }

    /// Reopens the feed on the story the family last listened to.
    private func resumeWhereLeftOff() {
        guard fables.isLoaded, selectedFableID == nil, let first = fables.fables.first else { return }
        let saved = fables.fables.first { $0.id == Fable.canonicalID(lastFableID) }
        select(saved ?? first)
        if let saved, saved.id != first.id {
            resumeHint = true
            Task {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                resumeHint = false
            }
        }
    }

    private func select(_ fable: Fable) {
        if selectedFableID != fable.id { completedCurrentVisit = false }
        selectedFableID = fable.id
        lastFableID = fable.id
        dragOffset = 0
    }

    /// Completing narration or explicitly marking the story at its end counts;
    /// navigation alone (paging, library, resume and OTA updates) does not.
    private func complete(_ fable: Fable) -> Bool {
        guard fable.id == selectedFableID, !isLocked(fable) else { return false }
        if !completedCurrentVisit {
            completedCurrentVisit = true
            badgeStore.markRead(fable.id)
        }
        // One narration consumes exactly one session slot. While this fable's
        // narration is still playing, its natural finish will count the slot —
        // a manual mark must not pre-consume it (mark-before-arm still counts:
        // finishing playback clears `active` before the notification posts, so
        // finish-time calls always reach the counter).
        if speech.activeFableID == fable.id { return false }
        return timerStore.storyFinished()
    }

    /// Bedtime flow: a narration finished naturally. Count it against the
    /// story timer, then roll straight into the next fable (screen-off
    /// audiobook mode) unless the timer says stop. Locked stories are
    /// skipped so a free account never stalls on a premium wall.
    private func handleNarrationFinish(finishedID: String?) {
        guard let finishedID, finishedID == selectedFableID,
              let i = fables.fables.firstIndex(where: { $0.id == finishedID }),
              !isLocked(fables.fables[i]), !complete(fables.fables[i]) else { return }
        var j = i + 1
        while j < fables.fables.count && isLocked(fables.fables[j]) { j += 1 }
        guard j < fables.fables.count else { return } // end of the unlocked run
        let next = fables.fables[j]
        select(next)
        speech.speak(fableID: next.id, text: next.body.joined(separator: " "))
    }

    private func isLocked(_ fable: Fable) -> Bool {
        !fables.isUnlocked(fable, premium: store.premium)
    }

    // MARK: - Vertical pager (one fable per screen, swipe up/down)
    private func cards(height: CGFloat) -> some View {
        ZStack {
            ForEach(Array(fables.fables.enumerated()), id: \.element.id) { i, fable in
                let rel = CGFloat(i - index)
                if abs(rel) <= 1.5 {
                    FableCard(
                        fable: fable,
                        locked: isLocked(fable),
                        isCurrent: i == index,
                        markedRead: i == index && completedCurrentVisit,
                        onMarkRead: {
                            if complete(fable) { speech.stop() }
                        },
                        onTap: { studyFable = fable },
                        onPagePan: { event in
                            guard i == index else { return }
                            handlePagePan(event, height: height)
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(y: rel * height + dragOffset)
                    .opacity(max(0.35, 1 - abs(rel + dragOffset / height) * 0.65))
                    .allowsHitTesting(i == index)
                    .accessibilityHidden(i != index)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Fable \(index + 1) of \(fables.fables.count)")
        .accessibilityAdjustableAction { direction in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                switch direction {
                case .increment:
                    movePage(by: 1)
                case .decrement:
                    movePage(by: -1)
                @unknown default:
                    break
                }
            }
        }
    }

    private func movePage(by increment: Int) {
        let next = index + increment
        guard fables.fables.indices.contains(next) else { return }
        speech.stop()
        select(fables.fables[next])
    }

    private func handlePagePan(_ event: FablePagePanEvent, height: CGFloat) {
        switch event {
        case .changed(let translation):
            let atStart = index == 0 && translation > 0
            let atEnd = index == fables.fables.count - 1 && translation < 0
            dragOffset = (atStart || atEnd) ? translation * 0.3 : min(max(translation, -height), height)
        case .ended(let translation, let velocity):
            // Project the remaining motion with the system's normal deceleration.
            endDrag(translation: translation, predicted: translation + 0.5 * velocity, height: height)
        case .cancelled:
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { dragOffset = 0 }
        }
    }

    private func endDrag(translation: CGFloat, predicted: CGFloat, height: CGFloat) {
        let threshold = height * 0.15
        // A quick short flick also advances the page, like system pagers.
        let flick = abs(predicted) > height * 0.5 && (predicted > 0) == (translation > 0)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            dragOffset = 0
            guard abs(translation) >= 20 else { return }
            if translation < 0, (translation < -threshold || flick) {
                movePage(by: 1)
            } else if translation > 0, (translation > threshold || flick) {
                movePage(by: -1)
            }
        }
    }

    // MARK: - Overlay UI

    private var hints: some View {
        VStack {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.25)) { showMenu = true }
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(minHeight: 44)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("menu_open"))
                Spacer()
            }
            .padding(.horizontal, 16)
            Spacer()
            VStack(spacing: 10) {
                dots
                if resumeHint {
                    Text(L10n.t("resume_toast"))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.15), in: Capsule())
                        .transition(.opacity)
                }
                Text(L10n.t("swipe_hint"))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.3), value: resumeHint)
            .padding(.bottom, 18)
        }
    }

    /// Bedtime timer, counted in stories: play N stories, then stop.
    /// (Owner 2026-11-24: removed from the feed top bar — the menu and the
    /// bedtime sheet own these controls now.)

    private var dots: some View {
        Group {
            if fables.fables.count > 10 {
                Text("\(index + 1) / \(fables.fables.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                HStack(spacing: 6) {
                    ForEach(fables.fables.indices, id: \.self) { i in
                        Circle()
                            .fill(i == index ? Color.white : Color.white.opacity(0.3))
                            .frame(width: 6, height: 6)
                    }
                }
            }
        }
        .accessibilityHidden(true) // The pager already announces position.
    }

    // MARK: - Menu drawer + sleep helpers

    /// A narrow transparent strip on the left edge: a rightward swipe here
    /// opens the menu. Deliberately SEPARATE from the pager's pan gesture —
    /// FablePagePan only reacts to vertical translation (see the skill's
    /// touch-down-offset pitfall), so a horizontal edge swipe can never turn
    /// a page or steal the card's taps.
    private var edgeSwipeToOpenMenu: some View {
        Color.clear
            .frame(width: 26)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        guard !showMenu else { return }
                        if value.translation.width > 55,
                           abs(value.translation.width) > abs(value.translation.height) * 1.2 {
                            withAnimation(.easeOut(duration: 0.25)) { showMenu = true }
                        }
                    }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
    }

    private var menuDrawer: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.25)) { showMenu = false }
                }
                .accessibilityLabel(Text(L10n.t("drawer_close")))
            MenuDrawerView(
                onClose: {
                    withAnimation(.easeOut(duration: 0.25)) { showMenu = false }
                },
                onAllFables: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    showLibrary = true
                },
                onBedtime: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    showBedtimeSheet = true
                },
                onPremium: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    gateRequest = .paywall
                },
                onRestore: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    gateRequest = .restorePurchases
                },
                onHelp: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    showHelp = true
                },
                onAbout: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    showAbout = true
                },
                onPolicy: { kind in
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    showPolicy = kind
                }
            )
        }
    }
}

/// Resolve the sheet from the current snapshot, not a captured fable value.
private struct CurrentFableStudy: View {
    let fableID: String
    let onUpgrade: () -> Void
    @EnvironmentObject private var fables: FableStore
    @EnvironmentObject private var store: StoreManager

    var body: some View {
        if let fable = fables.fables.first(where: { $0.id == fableID }) {
            StudySheet(fable: fable, locked: !fables.isUnlocked(fable, premium: store.premium), onUpgrade: onUpgrade)
        }
    }
}
