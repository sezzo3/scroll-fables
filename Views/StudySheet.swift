import SwiftUI

/// The "AI study layer": tap any fable for context, moral explanation and
/// parent discussion questions. MVP ships pre-generated content from
/// fables.json; later this becomes live AI calls through a small proxy.
struct StudySheet: View {
    let fable: Fable
    let locked: Bool
    let onUpgrade: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fable.coverEmoji + "  " + fable.title)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Text(fable.moral)
                        .font(.subheadline.italic())
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.top, 24)

                if locked {
                    lockedView
                } else {
                    section(icon: "lightbulb.fill", tint: .yellow, title: L10n.t("study_moral")) {
                        Text(fable.study.moralExplained)
                    }
                    section(icon: "books.vertical.fill", tint: .blue, title: L10n.t("study_origin")) {
                        Text(fable.study.origin)
                    }
                    section(icon: "sparkles", tint: .purple, title: L10n.t("study_didyouknow")) {
                        Text(fable.study.didYouKnow)
                    }
                    section(icon: "questionmark.bubble.fill", tint: .green, title: L10n.t("study_talk")) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(fable.study.discussionQuestions, id: \.self) { q in
                                HStack(alignment: .top, spacing: 10) {
                                    Circle().frame(width: 5, height: 5).padding(.top, 7)
                                    Text(q)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(Color(red: 0.07, green: 0.07, blue: 0.1).ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }

    private var lockedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 36))
                .foregroundStyle(.white.opacity(0.8))
                .padding(.top, 20)
            Text(L10n.t("study_locked_title"))
                .font(.headline)
                .foregroundStyle(.white)
            Text(L10n.t("study_locked_body"))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            Button(action: onUpgrade) {
                Text(L10n.t("study_plans"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(.horizontal, 8)
    }

    private func section<Content: View>(
        icon: String,
        tint: Color,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(tint)
            content()
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
                .lineSpacing(5)
        }
    }
}
