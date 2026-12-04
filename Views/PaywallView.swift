import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject private var store: StoreManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Text("🦊")
                        .font(.system(size: 56))
                        .accessibilityHidden(true)
                    Text(L10n.t("paywall_title"))
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text(L10n.t("paywall_body"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 32)

                VStack(alignment: .leading, spacing: 14) {
                    feature(icon: "square.stack.3d.up.fill", text: L10n.t("paywall_feature_stories"))
                    feature(icon: "lightbulb.fill", text: L10n.t("paywall_feature_moral"))
                    feature(icon: "questionmark.bubble.fill", text: L10n.t("paywall_feature_questions"))
                    feature(icon: "speaker.wave.2.fill", text: L10n.t("paywall_feature_audio"))
                    feature(icon: "calendar", text: L10n.t("paywall_feature_weekly"))
                }
                .padding(20)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                .padding(.horizontal, 20)

                if store.products.isEmpty {
                    if store.statusMessage == nil {
                        Text(L10n.t("paywall_loading"))
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.6))
                    } else {
                        Button(L10n.t("paywall_retry")) {
                            Task { await store.loadProducts() }
                        }
                        .font(.footnote)
                    }
                }

                VStack(spacing: 12) {
                    ForEach(store.products, id: \.id) { product in
                        Button {
                            Task { await store.purchase(product) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(product.displayName).font(.headline)
                                    Text(store.planNote(for: product)).font(.caption)
                                        .foregroundStyle(.white.opacity(0.7))
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(product.displayPrice).font(.headline.bold())
                                    Text(periodLabel(product))
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.7))
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                            .background(
                                store.isBestValue(product)
                                    ? Color.accentColor
                                    : Color.white.opacity(0.15),
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isPurchasing || store.isRestoring || store.premium)
                    }
                }
                .padding(.horizontal, 20)

                if store.justPurchased {
                    Text(L10n.t("paywall_unlocked"))
                        .font(.subheadline.bold())
                        .foregroundStyle(.green)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }

                if let message = store.statusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.yellow)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }

                Button(L10n.t("paywall_restore")) {
                    Task {
                        // A cancelled restore returns a nil message — keep the
                        // previous plan-load error visible instead of wiping it
                        // (otherwise the empty-products paywall shows "loading").
                        if let message = await store.restore()?.message {
                            store.statusMessage = message
                        }
                    }
                }
                .disabled(store.isPurchasing || store.isRestoring)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 4)

                VStack(spacing: 6) {
                    Text(L10n.t("paywall_renewal"))
                    HStack(spacing: 16) {
                        if let terms = URL(string: "https://thecurtain.online/app-terms/") {
                            Link(L10n.t("paywall_terms"), destination: terms)
                        }
                        if let privacy = URL(string: "https://thecurtain.online/app-privacy/") {
                            Link(L10n.t("paywall_privacy"), destination: privacy)
                        }
                    }
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.07, green: 0.07, blue: 0.1).ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .onAppear {
            store.resetBanner()
        }
        .task {
            await store.loadProducts()
        }
        .onChange(of: store.justPurchased) { _, purchased in
            guard purchased else { return }
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                dismiss()
            }
        }
        .onChange(of: store.premium) { _, isPremium in
            // Covers delayed approvals too (Ask to Buy) — the sheet closes
            // the moment premium actually lands.
            if isPremium, !store.isRestoring, !store.justPurchased,
               store.statusMessage != L10n.t("restore_done") { dismiss() }
        }
    }

    private func periodLabel(_ product: Product) -> String {
        if store.isLifetime(product) { return L10n.t("paywall_lifetime") }
        return store.isBestValue(product) ? L10n.t("paywall_year") : L10n.t("paywall_month")
    }

    private func feature(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.yellow)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
            Spacer()
        }
    }
}
