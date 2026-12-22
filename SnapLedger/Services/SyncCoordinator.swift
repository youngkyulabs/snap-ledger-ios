import Foundation
import SwiftData

/// One-way exporter from SwiftData to monthly CSV files.
@MainActor
struct SyncCoordinator {
    /// Checks whether storage folder bookmark is reachable.
    func isFolderReachable(in context: ModelContext) -> Bool? {
        guard let settings = try? CSVFolderAccess.fetchOrCreateSettings(in: context),
              let bookmark = settings.csvFolderBookmark else {
            return nil
        }
        guard let resolved = try? BookmarkStore.resolve(bookmark) else {
            return false
        }
        let url = resolved.url
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        return BookmarkStore.isReachableDirectory(url)
    }

    // MARK: - Export (App -> Files, One-way)

    /// Backfills all months to CSV files in the storage folder; `pruneStale` then deletes the `staleExports` files.
    func exportAll(in context: ModelContext, pruneStale: Bool) throws {
        let months = try monthsWithData(in: context)
        try CSVFolderAccess.withFolder(in: context) { folderURL in
            try exportMonths(Array(months.expenses), folderURL: folderURL, in: context)
            try exportReconciliationMonths(Array(months.reconciliations), folderURL: folderURL, in: context)
            try exportBudgetMonths(Array(months.budgets), folderURL: folderURL, in: context)
            if pruneStale {
                for name in try Self.staleExportNames(ExportFolderFiles.names(in: folderURL), months: months) {
                    try ExportFolderFiles.remove(folderURL.appendingPathComponent(name))
                }
            }
            try context.save()
        }
    }

    /// Monthly export files in the folder that `exportAll(pruneStale: true)` would delete.
    func staleExports(in context: ModelContext) throws -> [String] {
        let months = try monthsWithData(in: context)
        return try CSVFolderAccess.withFolder(in: context) { folderURL in
            try Self.staleExportNames(ExportFolderFiles.names(in: folderURL), months: months)
        }
    }

    /// Months with data per export kind; every read throws, so a failed fetch is never mistaken for no data.
    func monthsWithData(in context: ModelContext) throws -> ExportMonths {
        let expenses = Set(
            try context.fetch(FetchDescriptor<SavedEntry>())
                .map { MonthKey.of($0.date) }
        )
        // Entry saves also write the budget file of a future month, so the range reaches the latest entry.
        let current = MonthKey.of(Date())
        let latestEntry = expenses.max() ?? current
        return ExportMonths(
            expenses: expenses,
            reconciliations: try reconciliationMonthKeys(in: context),
            budgets: try budgetMonthKeys(asOf: max(current, latestEntry), in: context)
        )
    }

    /// Rewrites expense CSV files for specified months.
    func exportMonths(_ keys: [Int], folderURL: URL, in context: ModelContext) throws {
        let writer = CSVWriter(folder: folderURL)
        let allSaved = try context.fetch(FetchDescriptor<SavedEntry>())
        for key in keys {
            let rows = allSaved
                .filter { MonthKey.of($0.date) == key }
                .sorted { $0.savedAt < $1.savedAt }
                .map {
                    SavedRow(
                        date: $0.date,
                        description: $0.merchant,
                        category: $0.category,
                        amount: $0.amount,
                        note: $0.note
                    )
                }
            try writer.replaceMonth(monthKey: key, rows: rows)
        }
    }
}
