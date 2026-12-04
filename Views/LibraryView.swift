import SwiftUI

/// Searchable list of every fable — so families can jump straight to a
/// story instead of swiping from the beginning. Rows show the illustration
/// (or emoji), the title, the moral and a lock badge for premium stories.
struct LibraryView: View {
    @EnvironmentObject private var fables: FableStore
    @EnvironmentObject private var store: StoreManager
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let onSelect: (Fable) -> Void

    private var filtered: [Fable] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return fables.fables }
        return fables.fables.filter {
            $0.title.lowercased().contains(q)
                || $0.moral.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: L10n.t("no_match") + " “\(query)”.")
                } else {
                    List {
                        ForEach(filtered) { fable in
                            Button {
                                dismiss()
                                onSelect(fable)
                            } label: {
                                row(fable)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(L10n.t("all_fables"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button(L10n.t("done")) { dismiss() }
                }
            }
            .searchable(text: $query, prompt: L10n.t("search_prompt"))
        }
        .presentationDragIndicator(.visible)
    }

    private func row(_ fable: Fable) -> some View {
        let locked = !store.premium && fables.fableIndex(fable) >= fables.freeLimit
        return HStack(spacing: 14) {
            if let img = fable.coverImage,
               let url = Bundle.main.url(forResource: img, withExtension: "jpg") {
                // Tiny thumbnail straight from the bundled illustration.
                #if os(iOS)
                if let ui = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: ui).resizable().scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                #else
                if let ns = NSImage(contentsOfFile: url.path) {
                    Image(nsImage: ns).resizable().scaledToFill()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)
                }
                #endif
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(colors: fable.coverColors.map { Color(hex: $0) },
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(fable.coverEmoji).font(.title2)
                }
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(fable.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(fable.moral)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer()
            if locked {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.white.opacity(0.5))
                    .accessibilityLabel("Premium fable")
            }
        }
        .padding(.vertical, 2)
    }
}
