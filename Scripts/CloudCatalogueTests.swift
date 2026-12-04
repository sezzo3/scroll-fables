import Foundation

@main
struct CloudCatalogueTests {
    static func main() async throws {
        func fable(_ i: Int, _ title: String) -> Fable {
            Fable(id: "test-\(i)", title: title, moral: "Moral", body: ["Body"], coverEmoji: "📖", coverColors: [], coverImage: nil,
                  study: .init(moralExplained: "Explanation", origin: "Origin", didYouKnow: "Fact", discussionQuestions: []))
        }
        func entry(_ story: Fable, language: String, id: String? = nil) throws -> CloudCatalogue.Entry {
            .init(id: id ?? story.id, language: language, payload: try JSONEncoder().encode(story))
        }
        let first = try (1...50).map { try entry(fable($0, "English \($0)"), language: "en") }
        let extra = fable(51, "English 51")
        let wrongLanguage = try entry(fable(52, "Deutsch"), language: "de")
        let wrongID = try entry(fable(53, "Wrong ID"), language: "en", id: "other-id")
        let second = [try entry(extra, language: "en"), wrongLanguage, wrongID]
        let result = try await CloudCatalogue.fetch(language: "en") { (cursor: Int?) in
            cursor == nil ? (first, 2) : (second, nil)
        }
        precondition(result.count == 51 && result.contains(extra), "Follow cursors and ignore mismatched records")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let cache = CloudCatalogue.Cache(directory: temp)
        try cache.save(result, language: "en")
        let german = fable(51, "Deutsch 51")
        try cache.save([german], language: "de")
        precondition(cache.load(language: "en") == result && cache.load(language: "de") == [german])
        enum TestError: Error { case offline }
        do {
            let incomplete = try await CloudCatalogue.fetch(language: "en") { (cursor: Int?) in
                guard cursor == nil else { throw TestError.offline }
                return (first, 2)
            }
            try cache.save(incomplete, language: "en")
            preconditionFailure("Partial page results must not be committed")
        } catch TestError.offline { precondition(cache.load(language: "en") == result) }
        let updated = fable(51, "English correction")
        let replacement = try await CloudCatalogue.fetch(language: "en") { (_: Int?) in
            ([try entry(updated, language: "en")], nil)
        }
        try cache.save(replacement, language: "en")
        precondition(cache.load(language: "en") == [updated])
        let empty = try await CloudCatalogue.fetch(language: "en") { (_: Int?) in ([], nil) }
        try cache.save(empty, language: "en")
        precondition(cache.load(language: "en").isEmpty && cache.load(language: "de") == [german])
        let duplicate = try await CloudCatalogue.fetch(language: "en") { (_: Int?) in
            ([try entry(extra, language: "en"), try entry(updated, language: "en")], nil)
        }
        precondition(duplicate.isEmpty, "Ambiguous duplicate IDs must not pick a random story")
        let cancelled = Task {
            try await CloudCatalogue.fetch(language: "en") { (_: Int?) in
                withUnsafeCurrentTask { $0?.cancel() }
                return (first, nil)
            }
        }
        do { _ = try await cancelled.value; preconditionFailure("Cancellation must not return a snapshot") }
        catch is CancellationError {}
        try cache.save([extra], language: "en")
        do {
            try cache.save([], language: "en", write: { _, _ in throw TestError.offline })
            preconditionFailure("Disk write failure should be visible to the cache owner")
        } catch TestError.offline {
            let reopened = CloudCatalogue.Cache(directory: temp)
            precondition(reopened.load(language: "en").isEmpty, "Offline relaunch must not resurrect a withdrawn story")
            precondition(reopened.load(language: "de") == [german])
            try reopened.save([updated], language: "en")
            precondition(reopened.load(language: "en") == [updated], "A successful update clears the invalidation")
        }
        print("8 CloudKit catalogue regressions passed")
    }
}
