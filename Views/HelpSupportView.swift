import SwiftUI
import UIKit

/// Help & Support — a SEPARATE page (owner spec): support email front and
/// centre (copy / open Mail) plus the live policy pages in Safari.
struct HelpSupportView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var l10n: L10n
    @State private var copied = false
    /// Audit H3 (scoped): the only exit left here is the Mail app — policies
    /// are embedded in-app pages now, so they open as sheets without a gate.
    @State private var gateRequest: ParentDestination?
    @State private var showPolicy: PolicyKind?

    private let supportEmail = "thecurtain.online@gmail.com"
    private var mailtoURL: URL {
        URL(string: "mailto:\(supportEmail)?subject=\("Scroll the Fables".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    Text(L10n.t("help_intro"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))

                    emailCard

                    Text(L10n.t("help_policies_header"))
                        .font(.caption.weight(.bold))
                        .letterSpacing(1.2)
                        .foregroundStyle(.white.opacity(0.55))

                    policyRow(icon: "hand.raised", title: L10n.t("menu_privacy"), kind: .privacy)
                    policyRow(icon: "doc.plaintext", title: L10n.t("menu_terms"), kind: .terms)
                    policyRow(icon: "checkmark.shield", title: L10n.t("policy_gdpr"), kind: .gdpr)
                    policyRow(icon: "figure.2.and.child.holdinghands", title: L10n.t("policy_family"), kind: .family)

                    Text(L10n.t("help_offline_note"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(L10n.t("menu_help"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("done")) { dismiss() }
                }
            }
            // The only app exit left: Mail — still behind the gate (audit H3).
            .parentGate($gateRequest)
            .sheet(item: $showPolicy) { PolicyReaderView(kind: $0) }
        }
        .preferredColorScheme(.dark)
    }

    private var emailCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("help_email_label"))
                .font(.caption.weight(.bold))
                .letterSpacing(1.2)
                .foregroundStyle(.white.opacity(0.55))
            Text(supportEmail)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .textSelection(.enabled)
            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = supportEmail
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Label(copied ? L10n.t("help_copied") : L10n.t("help_copy"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    gateRequest = .external(mailtoURL)
                } label: {
                    Label(L10n.t("help_open_mail"), systemImage: "envelope")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    /// Embedded policy row: opens the localized in-app document — no Safari,
    /// no gate (owner decision 2026-11-24).
    private func policyRow(icon: String, title: String, kind: PolicyKind) -> some View {
        Button {
            showPolicy = kind
        } label: {
            HStack {
                Label(title, systemImage: icon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(14)
            .frame(minHeight: 48)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
