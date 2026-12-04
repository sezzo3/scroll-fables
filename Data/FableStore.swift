import Combine
import Foundation

/// One visible catalogue: the current language's bundle followed by its OTA snapshot.
@MainActor
final class FableStore: ObservableObject {
    @Published private(set) var fables: [Fable] = []
    @Published private(set) var loadError: String?
    @Published private(set) var language: String?
    private var bundled: [Fable] = []

    let freeLimit = 3
    var isLoaded: Bool { language != nil && !fables.isEmpty }

    func activate(language: String, cloud: [Fable]) {
        let candidates = language == "en" ? ["fables"] : ["fables.\(language)", "fables"]
        let url = candidates.lazy.compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "json")
                ?? Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Resources")
        }.first
        do {
            struct Library: Decodable { let fables: [Fable] }
            guard let url else { throw CocoaError(.fileNoSuchFile) }
            bundled = try JSONDecoder().decode(Library.self, from: Data(contentsOf: url)).fables
            loadError = bundled.isEmpty ? "No bundled fables found" : nil
        } catch {
            bundled = []
            loadError = "Could not load the bundled catalogue."
        }
        setSnapshot(cloud)
        self.language = language
    }

    private func setSnapshot(_ cloud: [Fable]) {
        let bundledIDs = Set(bundled.map(\.id))
        // If the bundle failed, never make cloud-only stories the free tier.
        let combined = bundled.isEmpty ? [] : bundled + cloud.filter { !bundledIDs.contains($0.id) }
        if combined != fables { fables = combined }
    }

    func applyCloudSnapshot(_ snapshot: [Fable], language: String) {
        guard self.language == language else { return }
        setSnapshot(snapshot)
    }

    func isUnlocked(_ fable: Fable, premium: Bool) -> Bool {
        let index = fableIndex(fable)
        return index != .max && (premium || index < freeLimit)
    }

    func fableIndex(_ fable: Fable) -> Int {
        fables.firstIndex(where: { $0.id == fable.id }) ?? .max
    }
}
