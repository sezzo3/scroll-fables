import Foundation

/// Device-only reading milestones. Distinct fable IDs live in UserDefaults —
/// nothing leaves the phone (Kids category + our "no data collected" policy).
@MainActor
final class BadgeStore: ObservableObject {
    @Published private(set) var readIDs: Set<String>

    /// (fables required, ui-strings key) — ascending.
    static let milestones: [(Int, String)] = [
        (1, "badge_1"), (3, "badge_3"), (5, "badge_5"), (10, "badge_10"), (25, "badge_25")
    ]

    init() {
        // Canonicalise legacy IDs on load: a v1 "row-pitcher" save must not
        // count as a second story when "crow-pitcher" is completed again.
        let raw = UserDefaults.standard.stringArray(forKey: "readFableIDs") ?? []
        readIDs = Set(raw.map(Fable.canonicalID))
        if raw != Array(readIDs).sorted() {
            UserDefaults.standard.set(Array(readIDs).sorted(), forKey: "readFableIDs")
        }
    }

    var count: Int { readIDs.count }

    /// Milestone counts the family has reached (ascending).
    var unlockedMilestones: [Int] {
        Self.milestones.map(\.0).filter { count >= $0 }
    }

    func markRead(_ id: String) {
        let canonical = Fable.canonicalID(id)
        guard readIDs.insert(canonical).inserted else { return }
        UserDefaults.standard.set(Array(readIDs).sorted(), forKey: "readFableIDs")
    }
}
