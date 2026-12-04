import SwiftUI

/// About — a SEPARATE page (owner spec): who makes the app, where the
/// stories come from, and the family's local reading badges (device-only).
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var badgeStore: BadgeStore
    @EnvironmentObject private var fables: FableStore

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = info?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    VStack(spacing: 6) {
                        Text("🦉").font(.system(size: 52)).accessibilityHidden(true)
                        Text("Scroll the Fables")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                        Text("\(L10n.t("about_version")) \(version)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.top, 8)

                    Text(L10n.t("about_intro"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    Text(L10n.t("about_source"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    Divider().overlay(.white.opacity(0.12)).padding(.horizontal, 40)

                    badgesSection

                    Text(L10n.t("about_operator"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.bottom, 20)
                }
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(L10n.t("menu_about"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("done")) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var badgesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("about_badges_header"))
                .font(.caption.weight(.bold))
                .letterSpacing(1.2)
                .foregroundStyle(.white.opacity(0.55))

            let total = max(fables.fables.count, 1)
            Text(L10n.t("badge_progress", "\(badgeStore.count)", "\(total)"))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))

            ForEach(BadgeStore.milestones, id: \.1) { count, key in
                let unlocked = badgeStore.count >= count
                HStack(spacing: 12) {
                    Image(systemName: unlocked ? "seal.fill" : "seal")
                        .font(.system(size: 22))
                        .foregroundStyle(unlocked ? .yellow : .white.opacity(0.3))
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t(key))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(unlocked ? .white : .white.opacity(0.5))
                        Text("\(count) × 📖")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                    if !unlocked {
                        Image(systemName: "lock")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.35))
                            .accessibilityLabel(Text(L10n.t("badge_locked")))
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(unlocked ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.horizontal, 20)
    }
}
