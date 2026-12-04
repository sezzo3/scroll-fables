import SwiftUI
import UIKit

/// The left slide-in menu: hamburger button + rightward edge swipe open it.
/// Items: Read (All Fables / Bedtime / Go Premium), Legal & Policies (embedded
/// localized policy pages — owner decision 2026-11-24), Settings (Restore
/// Purchases + language at the bottom, per owner spec). Every action closes
/// the drawer first, then runs.
struct MenuDrawerView: View {
    let onClose: () -> Void
    let onAllFables: () -> Void
    let onBedtime: () -> Void
    let onPremium: () -> Void
    let onRestore: () -> Void
    let onHelp: () -> Void
    let onAbout: () -> Void
    /// Embedded policy pages open as in-app sheets — no Safari, no gate.
    let onPolicy: (PolicyKind) -> Void

    @EnvironmentObject private var l10n: L10n
    @EnvironmentObject private var store: StoreManager

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                header
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        sectionTitle(L10n.t("drawer_section_read"))
                        row(icon: "books.vertical", title: L10n.t("all_fables"), action: onAllFables)
                        row(icon: "moon.stars", title: L10n.t("bedtime"), action: onBedtime)
                        premiumRow

                        sectionTitle(L10n.t("drawer_section_legal")).padding(.top, 14)
                        row(icon: "hand.raised", title: L10n.t("menu_privacy")) { onPolicy(.privacy) }
                        row(icon: "doc.plaintext", title: L10n.t("menu_terms")) { onPolicy(.terms) }
                        row(icon: "checkmark.shield", title: L10n.t("policy_gdpr")) { onPolicy(.gdpr) }
                        row(icon: "figure.2.and.child.holdinghands", title: L10n.t("policy_family")) { onPolicy(.family) }
                        row(icon: "questionmark.circle", title: L10n.t("menu_help"), action: onHelp)
                        row(icon: "info.circle", title: L10n.t("menu_about"), action: onAbout)

                        sectionTitle(L10n.t("drawer_section_settings")).padding(.top, 14)
                        restoreRow

                        languageSection.padding(.top, 14)
                    }
                    .padding(.vertical, 8)
                }

                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
        }
        .frame(maxWidth: 320)
        .frame(maxHeight: .infinity)
        .background(Color(red: 0.1, green: 0.11, blue: 0.16).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .task { await store.loadSharingMetadata() }
    }

    // MARK: - Pieces

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("🦉").font(.system(size: 34)).accessibilityHidden(true)
                Text("Scroll the Fables")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("drawer_close"))
        }
        .padding(.vertical, 16)
    }

    private var premiumRow: some View {
        Group {
            if store.premium {
                VStack(alignment: .leading, spacing: 3) {
                    Label(L10n.t("premium_active"), systemImage: "crown.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.yellow)
                    if store.allPlansShareable {
                        Text(L10n.t("premium_family_note"))
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.vertical, 6)
            } else {
                row(icon: "crown", title: L10n.t("go_premium"), action: onPremium, accent: .yellow)
            }
        }
    }

    private var restoreRow: some View {
        row(icon: "arrow.clockwise", title: L10n.t("menu_restore"), action: onRestore)
            .disabled(store.isPurchasing || store.isRestoring)
    }

    /// Language at the BOTTOM of the menu (owner spec): instant switch —
    /// every view observes L10n, so no reload dance beyond the fable JSONs.
    private var languageSection: some View {
        Menu {
            Section(L10n.t("language")) {
                Button(L10n.t("auto")) { l10n.override = "auto" }
                ForEach(L10n.supported.filter { $0 != "en" }, id: \.self) { code in
                    Button(displayName(code)) { l10n.override = code }
                }
                Button("English") { l10n.override = "en" }
            }
        } label: {
            HStack {
                rowLabel(icon: "globe", title: displayName(l10n.language == "en" ? "en" : l10n.language))
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(L10n.t("language")), \(displayName(l10n.language))")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("The Curtain · v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(.bottom, 12)
    }

    // MARK: - Row builders

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .letterSpacing(1.2)
            .foregroundStyle(.white.opacity(0.45))
            .padding(.top, 6)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(icon: String, title: String, action: @escaping () -> Void, accent: Color = .white) -> some View {
        Button {
            action()
        } label: {
            rowLabel(icon: icon, title: title, accent: accent)
                .frame(minHeight: 44)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(icon: String, title: String, accent: Color = .white) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(accent.opacity(0.92))
    }

    private func displayName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)
            .map { $0.capitalized } ?? code
    }
}

/// Small helper so section titles can letter-space without repeating
/// modifiers (SwiftUI has no native `.letterSpacing` on Text chaining with
/// `.font` in one line for our style guide).
extension Text {
    func letterSpacing(_ spacing: CGFloat) -> Text {
        return self.kerning(spacing)
    }
}
