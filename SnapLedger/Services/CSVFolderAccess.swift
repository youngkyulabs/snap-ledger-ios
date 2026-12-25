import Foundation
import OSLog
import SwiftData

private let log = Logger(subsystem: "com.youngkyu.snapledger", category: "export")

/// Helper for safely accessing security-scoped CSV storage folder.
@MainActor
enum CSVFolderAccess {
    enum AccessError: LocalizedError {
        case noCSVFolder
        case bookmarkResolveFailed(underlying: any Error)
        case folderUnavailable

        var errorDescription: String? {
            switch self {
            case .noCSVFolder: "CSV 폴더가 설정되어 있지 않아요. 설정에서 폴더를 먼저 선택해 주세요."
            case .bookmarkResolveFailed(let err): "폴더 권한을 복구하지 못했어요: \(err.localizedDescription)"
            case .folderUnavailable:
                "저장 폴더를 찾을 수 없어요. 폴더가 삭제됐거나 이동했을 수 있어요. 설정 → 저장 폴더에서 다시 선택해 주세요."
            }
        }
    }

    static func fetchOrCreateSettings(in context: ModelContext) throws -> AppSettings {
        let existing = try context.fetch(FetchDescriptor<AppSettings>())
        if let first = existing.first { return first }
        let new = AppSettings()
        context.insert(new)
        try context.save()
        return new
    }

    static func withFolder<T>(
        in context: ModelContext,
        _ body: (URL) throws -> T
    ) throws -> T {
        let resolved = try resolveFolder(in: context)
        let didStart = resolved.url.startAccessingSecurityScopedResource()
        defer { if didStart { resolved.url.stopAccessingSecurityScopedResource() } }
        try ensureReachable(resolved.url)
        // Renew before the body so a failing export does not leave the stale bookmark in place.
        resolved.refreshStaleBookmarkIfNeeded(in: context)
        return try body(resolved.url)
    }

    /// Exports to the folder when one is set; a failure is logged and never undoes the save that asked for it.
    /// Returns whether the export ran to the end.
    @discardableResult
    static func exportBestEffort(in context: ModelContext, _ export: (URL) throws -> Void) -> Bool {
        do {
            try withFolder(in: context, export)
            return true
        } catch AccessError.noCSVFolder {
            return false
        } catch {
            log.error("CSV export failed: \(String(describing: error))")
            return false
        }
    }

    /// Validated folder URL and security-scope context.
    private struct ResolvedFolder {
        let url: URL
        let settings: AppSettings
        let isStale: Bool

        /// Renews and persists a stale security-scoped bookmark.
        func refreshStaleBookmarkIfNeeded(in context: ModelContext) {
            guard isStale, let refreshed = try? BookmarkStore.makeBookmark(for: url) else { return }
            settings.csvFolderBookmark = refreshed
            try? context.save()
        }
    }

    private static func resolveFolder(in context: ModelContext) throws -> ResolvedFolder {
        let settings = try fetchOrCreateSettings(in: context)
        guard let bookmark = settings.csvFolderBookmark else {
            throw AccessError.noCSVFolder
        }
        do {
            let resolved = try BookmarkStore.resolve(bookmark)
            return ResolvedFolder(url: resolved.url, settings: settings, isStale: resolved.isStale)
        } catch {
            throw AccessError.bookmarkResolveFailed(underlying: error)
        }
    }

    private static func ensureReachable(_ folderURL: URL) throws {
        guard BookmarkStore.isReachableDirectory(folderURL) else {
            throw AccessError.folderUnavailable
        }
    }
}
