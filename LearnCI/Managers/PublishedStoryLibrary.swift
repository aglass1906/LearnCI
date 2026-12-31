import Foundation
import Observation
import Supabase
import SwiftData

protocol PublishedStoryBackend {
    func fetchSummaries(userID: UUID) async throws -> [PublishedStorySummaryDTO]
    /// Returns nil when the row is gone or no longer visible.
    func fetchRevision(id: UUID, userID: UUID) async throws -> PublishedStoryRevisionDTO?
    func fetchPackage(id: UUID, userID: UUID) async throws -> PublishedStoryPackageDTO?
}

struct SupabasePublishedStoryBackend: PublishedStoryBackend {
    let client: SupabaseClient

    private func visible(_ query: PostgrestFilterBuilder, to userID: UUID) -> PostgrestFilterBuilder {
        query.or("user_id.eq.\(userID.uuidString.lowercased()),is_public.eq.true")
    }

    func fetchSummaries(userID: UUID) async throws -> [PublishedStorySummaryDTO] {
        let query = client.from("stories")
            .select(PublishedStorySummaryDTO.columns)
            .not("published_package_json", operator: .is, value: "null")
        let response = try await visible(query, to: userID).order("updated_at", ascending: false).execute()
        return try JSONDecoder().decode([PublishedStorySummaryDTO].self, from: response.data)
    }

    func fetchRevision(id: UUID, userID: UUID) async throws -> PublishedStoryRevisionDTO? {
        let query = client.from("stories").select(PublishedStoryRevisionDTO.columns).eq("id", value: id.uuidString.lowercased())
        let response = try await visible(query, to: userID).execute()
        return try JSONDecoder().decode([PublishedStoryRevisionDTO].self, from: response.data).first
    }

    func fetchPackage(id: UUID, userID: UUID) async throws -> PublishedStoryPackageDTO? {
        let query = client.from("stories").select(PublishedStoryPackageDTO.columns).eq("id", value: id.uuidString.lowercased())
        let response = try await visible(query, to: userID).execute()
        return try PublishedStoryPackageDTO.decodeFirst(from: response.data)
    }
}

/// Syncs the published story library and opens validated packages.
@Observable
final class PublishedStoryLibrary {
    private(set) var isSyncing = false
    private(set) var syncFailed = false
    private(set) var hasSynced = false

    @ObservationIgnored let mediaCache: PublishedStoryMediaCache
    @ObservationIgnored private let backend: PublishedStoryBackend
    @ObservationIgnored private let packageCache: PublishedStoryPackageCache
    @ObservationIgnored private let log: (String) -> Void

    init(
        backend: PublishedStoryBackend,
        packageCache: PublishedStoryPackageCache = PublishedStoryPackageCache(),
        mediaCache: PublishedStoryMediaCache = PublishedStoryMediaCache(),
        log: @escaping (String) -> Void = { Logger.error($0, category: .network) }
    ) {
        self.backend = backend
        self.packageCache = packageCache
        self.mediaCache = mediaCache
        self.log = log
    }

    convenience init(authManager: AuthManager) {
        self.init(backend: SupabasePublishedStoryBackend(client: authManager.supabase))
    }

    // MARK: Sync

    /// Replaces the cached summaries with the server's list. Failures keep the cache and
    /// are reported through `syncFailed`.
    @discardableResult
    func sync(context: ModelContext, userID: String) async -> Bool {
        guard let uid = UUID(uuidString: userID), !isSyncing else { return false }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let rows = try await backend.fetchSummaries(userID: uid)
                .filter { $0.is_public == true || $0.user_id == uid }
            let local = try context.fetch(FetchDescriptor<PublishedStorySummary>())
            var existing = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var kept = Set<UUID>()
            for row in rows where kept.insert(row.id).inserted {
                if let summary = existing.removeValue(forKey: row.id) {
                    summary.apply(row)
                } else {
                    context.insert(PublishedStorySummary(dto: row))
                }
            }
            for stale in local where !kept.contains(stale.id) { context.delete(stale) }
            try context.save()
            packageCache.retain(kept)
            syncFailed = false
            hasSynced = true
            return true
        } catch {
            if !Self.isCancellation(error) {
                syncFailed = true
                log("[PublishedStories] Library sync failed: \(Self.errorKind(error))")
            }
            return false
        }
    }

    func clearCache(context: ModelContext) {
        for summary in (try? context.fetch(FetchDescriptor<PublishedStorySummary>())) ?? [] {
            context.delete(summary)
        }
        try? context.save()
        packageCache.clear()
        mediaCache.clear()
        hasSynced = false
    }

    // MARK: Opening

    func open(id: UUID, userID: String?, context: ModelContext?) async throws -> PublishedStoryAdapter {
        do {
            guard let uid = userID.flatMap(UUID.init(uuidString:)) else { throw PublishedStoryError.unavailable }
            return try await load(id: id, userID: uid)
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            let failure = (error as? PublishedStoryError) ?? .network
            log("[PublishedStories] Cannot open \(id.uuidString.lowercased()): \(failure.logDetail)")
            if failure == .unavailable, let context {
                let descriptor = FetchDescriptor<PublishedStorySummary>(predicate: #Predicate { $0.id == id })
                for summary in (try? context.fetch(descriptor)) ?? [] { context.delete(summary) }
                StoryStudyStore().discard(storyRowID: id, in: context)
                try? context.save()
            }
            throw failure
        }
    }

    private func load(id: UUID, userID: UUID) async throws -> PublishedStoryAdapter {
        let cached = packageCache.entry(for: id)
        if let cached {
            let revision: PublishedStoryRevisionDTO?
            do {
                revision = try await backend.fetchRevision(id: id, userID: userID)
            } catch {
                if Self.isCancellation(error) { throw error }
                // Offline: the last valid package stays readable.
                return try await Self.adapt(id: id, data: cached.package)
            }
            guard let revision else {
                packageCache.remove(id)
                throw PublishedStoryError.unavailable
            }
            if let updatedAt = revision.updated_at, updatedAt == cached.updatedAt,
               let story = try? await Self.adapt(id: id, data: cached.package) {
                return story
            }
        }

        guard let row = try await backend.fetchPackage(id: id, userID: userID) else {
            packageCache.remove(id)
            throw PublishedStoryError.unavailable
        }
        guard let data = row.package else { throw PublishedStoryError.missingPackage }
        let story = try await Self.adapt(id: id, data: data)
        packageCache.store(.init(updatedAt: row.updatedAt, package: data), for: id)
        return story
    }

    @concurrent
    private nonisolated static func adapt(id: UUID, data: Data) async throws -> PublishedStoryAdapter {
        PublishedStoryAdapter(rowID: id, package: try PublishedStoryValidator.decode(data))
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func errorKind(_ error: Error) -> String {
        if let error = error as? PostgrestError { return "postgrest \(error.code ?? "unknown")" }
        if let error = error as? URLError { return "url \(error.code.rawValue)" }
        if error is DecodingError { return "decoding" }
        return String(describing: type(of: error))
    }
}
