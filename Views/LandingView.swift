import SwiftUI

/// The app opens here — branding, the language section and the two ways
/// into the stories (continue where you left off, or start from the top).
struct LandingView: View {
    @EnvironmentObject private var l10n: L10n
    @EnvironmentObject private var fables: FableStore
    @EnvironmentObject private var speech: SpeechService
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var timerStore: SleepTimerStore
    @EnvironmentObject private var reminderStore: ReminderStore
    @AppStorage("lastFableID") private var lastFableID = ""
    let onEnter: () -> Void

    @State private var showMenu = false
    @State private var showHelp = false
    @State private var showAbout = false
    @State private var showPolicy: PolicyKind?
    @State private var showBedtimeSheet = false
    @State private var showLibrary = false
    @State private var librarySelection: Fable?
    @State private var showPaywallSheet = false
    /// Parental-gate target: paywall only now — policies are embedded in-app
    /// (owner decision 2026-11-24), so no Safari links remain on this screen.
    @State private var gateRequest: ParentDestination?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.07, blue: 0.1),
                         Color(red: 0.12, green: 0.16, blue: 0.22)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    Spacer(minLength: 8)
                    Text("🦉")
                        .font(.system(size: 64))
                        .accessibilityHidden(true)
                    Text("Scroll the Fables")
                        .font(.system(.largeTitle, design: .serif).weight(.bold))
                        .foregroundStyle(.white)
                    Text(L10n.t("landing_tagline"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    Spacer(minLength: 8)

                    VStack(spacing: 14) {
                        if hasSavedFable {
                            landingButton(title: L10n.t("continue_reading"), icon: "book.fill", filled: true) {
                                onEnter()
                            }
                        }
                        landingButton(
                            title: L10n.t("start_reading"),
                            icon: "sparkles",
                            filled: !hasSavedFable
                        ) {
                            lastFableID = "" // start over = top of the feed
                            speech.stop()
                            onEnter()
                        }
                        Button {
                            showLibrary = true
                        } label: {
                            Label(L10n.t("all_fables"), systemImage: "books.vertical")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 32)
                    Spacer(minLength: 8)
                    footerLinks
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 640, alignment: .center)
            }

            if !showMenu { edgeSwipeToOpenMenu }

            // Hamburger top-left: opens the same drawer as the feed.
            VStack {
                HStack {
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
            }

            if showMenu {
                menuDrawer
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showHelp) { HelpSupportView() }
        .sheet(isPresented: $showAbout) { AboutView() }
        .sheet(item: $showPolicy) { PolicyReaderView(kind: $0) }
        .sheet(isPresented: $showBedtimeSheet) { BedtimeSheetView() }
        .sheet(isPresented: $showLibrary, onDismiss: {
            guard let selected = librarySelection else { return }
            librarySelection = nil
            guard let current = fables.fables.first(where: { $0.id == selected.id }) else { return }
            guard fables.isUnlocked(current, premium: store.premium) else {
                gateRequest = .paywall
                return
            }
            lastFableID = current.id
            speech.stop()
            onEnter()
        }) {
            LibraryView { librarySelection = $0 }
        }
        .sheet(isPresented: $showPaywallSheet) { PaywallView() }
        // Audit H3: paywall AND external links both open behind the gate.
        .parentGate($gateRequest,
                    onPaywall: { showPaywallSheet = true })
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
                    // Audit M5: All Fables opens the library, not the feed.
                    showLibrary = true
                },
                onBedtime: {
                    withAnimation(.easeOut(duration: 0.2)) { showMenu = false }
                    // Audit M5: Bedtime opens the bedtime sheet.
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

    /// Audit M6: the same left-edge swipe opens the menu on the landing page.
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

    /// Landing footer: Privacy Policy · Terms of Service · Help & Support —
    /// embedded in-app policy pages (owner decision 2026-11-24).
    private var footerLinks: some View {
        HStack(spacing: 18) {
            Button(L10n.t("menu_privacy")) { showPolicy = .privacy }
            Button(L10n.t("menu_terms")) { showPolicy = .terms }
            Button(L10n.t("menu_help")) { showHelp = true }
        }
        .font(.footnote)
        .foregroundStyle(.white.opacity(0.55))
    }

    private var hasSavedFable: Bool {
        fables.isLoaded && fables.fables.contains { $0.id == Fable.canonicalID(lastFableID) }
    }

    private func landingButton(title: String, icon: String, filled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(
                    filled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.white.opacity(0.12)),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}
