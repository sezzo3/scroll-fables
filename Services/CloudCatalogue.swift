import Foundation

/// The cache is written only after a complete catalogue query succeeds.
enum CloudCatalogue {
    struct Entry {
        let id: String
        let language: String
        let payload: Data
    }

    static func fetch<Cursor>(language: String,
                              page: (Cursor?) async throws -> ([Entry], Cursor?)) async throws -> [Fable] {
        var cursor: Cursor?
        var found: [String: Fable] = [:]
        var seen: Set<String> = []
        repeat {
            try Task.checkCancellation()
            let (rows, next) = try await page(cursor)
            try Task.checkCancellation()
            for row in rows {
                guard row.language == language, !row.id.isEmpty, row.id == Fable.canonicalID(row.id),
                      let fable = try? JSONDecoder().decode(Fable.self, from: row.payload), fable.id == row.id,
                      !fable.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      fable.body.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { continue }
                if seen.insert(row.id).inserted { found[row.id] = fable }
                else { found.removeValue(forKey: row.id) }
            }
            cursor = next
        } while cursor != nil
        return found.values.sorted { $0.id < $1.id }
    }

    struct Cache {
        let directory: URL
        private struct Snapshot: Codable {
            let language: String
            let fables: [Fable]
        }

        func load(language: String) -> [Fable] {
            guard !UserDefaults.standard.bool(forKey: invalidationKey(language)),
                  let file = file(language), let data = try? Data(contentsOf: file),
                  let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
                  snapshot.language == language else { return [] }
            return snapshot.fables
        }

        func save(_ fables: [Fable], language: String,
                  write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) throws {
            guard let file = file(language) else { return }
            let key = invalidationKey(language)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(Snapshot(language: language, fables: fables))
                try write(data, file)
                UserDefaults.standard.removeObject(forKey: key)
            } catch {
                // Never serve a superseded snapshot after a failed disk replacement.
                UserDefaults.standard.set(true, forKey: key)
                try? FileManager.default.removeItem(at: file)
                throw error
            }
        }

        private func invalidationKey(_ language: String) -> String {
            "invalidatedCloudCache/\(directory.lastPathComponent)/\(language)"
        }

        private func file(_ language: String) -> URL? {
            guard language.range(of: "^[A-Za-z]+(-[A-Za-z]+)*$", options: .regularExpression) != nil else { return nil }
            return directory.appendingPathComponent("snapshot-\(language).json")
        }
    }
}
