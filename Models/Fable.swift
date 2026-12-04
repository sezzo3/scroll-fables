import Foundation

/// One fable: the swipeable unit of the feed.
struct Fable: Identifiable, Codable, Equatable {
    static func canonicalID(_ id: String) -> String {
        // Earlier Arabic and Simplified Chinese catalogues saved this typo.
        id == "row-pitcher" ? "crow-pitcher" : id
    }

    let id: String
    let title: String
    let moral: String
    let body: [String]          // 1-3 short paragraphs, shown as one card
    let coverEmoji: String      // fallback when no illustration
    let coverColors: [String]   // gradient stops for the fallback cover
    let coverImage: String?     // Milo Winter illustration file name (bundle .jpg)
    let study: Study

    struct Study: Codable, Equatable {
        let moralExplained: String
        let origin: String
        let didYouKnow: String
        let discussionQuestions: [String]
    }
}
