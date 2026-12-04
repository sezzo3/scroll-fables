import SwiftUI

/// The four policy documents embedded in the app (owner decision 2026-11-24):
/// localized JSON resources so every shipped language has full legal text.
/// The web pages (thecurtain.online/app-privacy/ etc.) stay live for the
/// App Store Connect privacy-policy URL and site footer — they are not the
/// in-app reading surface anymore.
enum PolicyKind: String, CaseIterable, Identifiable {
    case privacy = "privacy-policy"
    case terms = "terms-of-use"
    case gdpr = "gdpr-compliance"
    case family = "family-children-policy"

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .privacy: return "menu_privacy"
        case .terms: return "menu_terms"
        case .gdpr: return "policy_gdpr"
        case .family: return "policy_family"
        }
    }

    var sfSymbol: String {
        switch self {
        case .privacy: return "hand.raised"
        case .terms: return "doc.plaintext"
        case .gdpr: return "checkmark.shield"
        case .family: return "figure.2.and.child.holdinghands"
        }
    }
}

/// Decoded policy document: title, date, optional translation note, sections.
struct PolicyDocument: Codable {
    struct Section: Codable, Identifiable {
        let title: String
        let body: String
        var id: String { title }
    }
    let title: String
    let updated: String
    let introNote: String?
    let sections: [Section]

    enum CodingKeys: String, CodingKey {
        case title, updated, sections
        case introNote = "intro_note"
    }
}

/// Loads `policies.<language>.json` from the bundle, falling back to English.
enum PolicyContent {
    static func load(_ kind: PolicyKind, language: String) -> PolicyDocument? {
        let candidates = [language, "en"]
        for code in candidates {
            guard code != "auto" else { continue }
            if let url = Bundle.main.url(forResource: "policies.\(code)", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let all = try? JSONDecoder().decode([String: PolicyDocument].self, from: data),
               let doc = all[kind.rawValue] {
                return doc
            }
        }
        return nil
    }
}

/// Full-screen reader for one embedded policy document.
struct PolicyReaderView: View {
    let kind: PolicyKind
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var l10n: L10n

    var body: some View {
        NavigationStack {
            Group {
                if let doc = PolicyContent.load(kind, language: l10n.language) {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(doc.updated)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.55))
                            if let note = doc.introNote {
                                Text(note)
                                    .font(.caption.italic())
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            ForEach(doc.sections) { section in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(section.title)
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                    Text(section.body)
                                        .font(.subheadline)
                                        .foregroundStyle(.white.opacity(0.82))
                                        .lineSpacing(4)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    // Should never happen: the English file is always bundled.
                    Text(L10n.t("help_offline_note"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .navigationTitle(L10n.t(kind.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("done")) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
