import CloudKit
import Foundation

/// Reads the public catalogue. No user account or private CloudKit data is used.
@MainActor
final class CloudContentService {
    static let enabled = true
    private let containerID = "iCloud.com.sezginb.scrollfables"
    private let recordType = "Fable"
    private let cache: CloudCatalogue.Cache

    init() {
        #if DEBUG
        let environment = "development"
        #else
        let environment = "production"
        #endif
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = .init(directory: base.appendingPathComponent("CloudFables-\(environment)-v1", isDirectory: true))
        #if DEBUG
        if Self.enabled, ProcessInfo.processInfo.arguments.contains("--cloudkit-seed") {
            Task { await seedSchemaProbe() }
        }
        #endif
    }

    func cached(language: String) -> [Fable] {
        guard Self.enabled,
              !ProcessInfo.processInfo.arguments.contains("--disable-cloud-fables-for-testing") else { return [] }
        return cache.load(language: language)
    }

    /// A nil result means keep the last known snapshot; [] is a successful withdrawal.
    func fetch(language: String) async -> [Fable]? {
        guard Self.enabled, !Task.isCancelled else { return nil }
        // Test-only launch flag (UI tests pin the 10-fable catalogue); never
        // set by the shipped app. Kept alongside `cached` so both paths gate
        // on the same switch in every build configuration.
        if ProcessInfo.processInfo.arguments.contains("--disable-cloud-fables-for-testing") { return nil }
        let database = CKContainer(identifier: containerID).publicCloudDatabase
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(format: "lang == %@", language))
        do {
            let snapshot = try await CloudCatalogue.fetch(language: language) { (cursor: CKQueryOperation.Cursor?) in
                try await Self.fetchPage(database: database, query: query, cursor: cursor)
            }
            try Task.checkCancellation()
            return snapshot
        } catch {
            // Failure is not an empty catalogue. Keep playing cached/bundled content.
            return nil
        }
    }

    func cache(_ snapshot: [Fable], language: String) {
        try? cache.save(snapshot, language: language)
    }

    nonisolated private static func fetchPage(database: CKDatabase, query: CKQuery,
                                              cursor: CKQueryOperation.Cursor?) async throws -> PageDelivery.Page {
        let operation = cursor.map { CKQueryOperation(cursor: $0) } ?? CKQueryOperation(query: query)
        let delivery = PageDelivery()
        operation.resultsLimit = 50
        operation.desiredKeys = ["fableID", "lang", "json"]
        operation.qualityOfService = .utility
        operation.recordMatchedBlock = { _, result in delivery.append(result) }
        operation.queryResultBlock = { result in delivery.finish(result) }
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                if delivery.start(continuation) { database.add(operation) }
            }
        }, onCancel: {
            delivery.cancel()
            operation.cancel()
        })
    }

    #if DEBUG
    /// Development only. The probe is intentionally not a valid catalogue entry.
    private func seedSchemaProbe() async {
        let probe = CKRecord(recordType: recordType, recordID: .init(recordName: "probe-schema-seed"))
        probe["fableID"] = "probe-schema-seed"
        probe["lang"] = "en"
        probe["json"] = "{}"
        let database = CKContainer(identifier: containerID).publicCloudDatabase
        _ = try? await database.save(probe)
    }
    #endif
}

/// CKOperation callbacks and the cancellation handler can arrive on different queues.
private final class PageDelivery: @unchecked Sendable {
    typealias Page = ([CloudCatalogue.Entry], CKQueryOperation.Cursor?)
    private let lock = NSLock()
    private var rows: [CloudCatalogue.Entry] = []
    private var recordError: Error?
    private var continuation: CheckedContinuation<Page, Error>?
    private var cancelled = false

    func start(_ continuation: CheckedContinuation<Page, Error>) -> Bool {
        let started = lock.withLock {
            guard !cancelled else { return false }
            self.continuation = continuation
            return true
        }
        if !started { continuation.resume(throwing: CancellationError()) }
        return started
    }

    func append(_ result: Result<CKRecord, Error>) {
        lock.withLock {
            guard continuation != nil else { return }
            switch result {
            case .failure(let error): recordError = error
            case .success(let record):
                guard let id = record["fableID"] as? String,
                      let language = record["lang"] as? String,
                      let json = record["json"] as? String else { return }
                rows.append(.init(id: id, language: language, payload: Data(json.utf8)))
            }
        }
    }

    func finish(_ result: Result<CKQueryOperation.Cursor?, Error>) {
        typealias Terminal = (CheckedContinuation<Page, Error>, Result<Page, Error>)
        let terminal = lock.withLock { () -> Terminal? in
            guard let continuation else { return nil }
            self.continuation = nil
            let completed = result.flatMap { cursor -> Result<Page, Error> in
                if let recordError { return .failure(recordError) }
                return .success((rows, cursor))
            }
            return (continuation, completed)
        }
        if let (continuation, completed) = terminal { continuation.resume(with: completed) }
    }

    func cancel() {
        let pending = lock.withLock {
            cancelled = true
            let pending = continuation
            continuation = nil
            return pending
        }
        pending?.resume(throwing: CancellationError())
    }
}
