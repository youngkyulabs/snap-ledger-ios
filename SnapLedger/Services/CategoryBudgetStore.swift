import Foundation
import SwiftData

struct CategoryBudgetStore {
    /// Resolves effective limit for a category in the specified month.
    static func resolveLimit(in budgets: [CategoryBudget], category: String, asOf month: Int) -> Int? {
        let effective = budgets
            .filter { $0.category == category && $0.effectiveFrom <= month }
            // Devices that set one month before syncing leave a row each; the latest edit wins on every device.
            .max { ($0.effectiveFrom, $0.updatedAt, $0.monthlyLimit) < ($1.effectiveFrom, $1.updatedAt, $1.monthlyLimit) }
        guard let limit = effective?.monthlyLimit, limit > 0 else { return nil }
        return limit
    }

    /// Resolves all effective budget items as of the specified month.
    static func resolveAll(in budgets: [CategoryBudget], asOf month: Int, presets: [String]) -> [BudgetCSVRow] {
        let offList = Set(budgets.map { $0.category }).subtracting(presets).sorted()
        return (presets + offList).compactMap { category in
            guard let limit = resolveLimit(in: budgets, category: category, asOf: month) else { return nil }
            return BudgetCSVRow(category: category, limit: limit)
        }
    }

    /// Sums the effective limits of every category in the specified month; `overrides` replace stored limits (0 clears one).
    static func totalLimit(in budgets: [CategoryBudget], asOf month: Int, overrides: [String: Int] = [:]) -> Int {
        Set(budgets.map(\.category)).union(overrides.keys).reduce(0) { total, category in
            total + (overrides[category] ?? resolveLimit(in: budgets, category: category, asOf: month) ?? 0)
        }
    }

    /// Sets category limit starting from the specified month.
    @MainActor
    func setLimit(_ limit: Int, for category: String, effectiveFrom month: Int, in context: ModelContext) throws {
        let descriptor = FetchDescriptor<CategoryBudget>(
            predicate: #Predicate { $0.category == category && $0.effectiveFrom == month }
        )
        let copies = try context.fetch(descriptor)
        if copies.isEmpty {
            context.insert(CategoryBudget(category: category, monthlyLimit: limit, effectiveFrom: month))
        }
        // Every copy is written, not deleted: two devices could each delete the other's and leave none.
        let now = Date.now
        for copy in copies {
            copy.monthlyLimit = limit
            copy.updatedAt = now
        }
        try context.save()
    }

    /// Sets category limit for a single month, bounding subsequent carryover.
    @MainActor
    func setLimitForSingleMonth(_ limit: Int, for category: String, month: Int, in context: ModelContext) throws {
        let records = try context.fetch(FetchDescriptor<CategoryBudget>(
            predicate: #Predicate { $0.category == category }
        ))
        let nextMonth = MonthKey.next(month)
        let hasExplicitNext = records.contains { $0.effectiveFrom == nextMonth }
        // Look up effective limit for next month prior to edit.
        let carry = CategoryBudgetStore.resolveLimit(in: records, category: category, asOf: nextMonth) ?? 0

        try setLimit(limit, for: category, effectiveFrom: month, in: context)

        // Create boundary record for next month if needed to preserve carryover.
        if !hasExplicitNext && limit != carry {
            // Dated 1970, so a limit typed for that month on another device wins over this copy of the old one.
            context.insert(CategoryBudget(
                category: category, monthlyLimit: carry, effectiveFrom: nextMonth,
                updatedAt: Date(timeIntervalSince1970: 0)
            ))
            try context.save()
        }
    }

    /// Saves an edited limit: a past month changes only that month, later months carry it forward.
    /// Returns false without writing when the stored limit already matches.
    @MainActor
    @discardableResult
    func applyLimitEdit(
        _ limit: Int,
        for category: String,
        month: Int,
        currentMonth: Int,
        in context: ModelContext
    ) throws -> Bool {
        let records = try context.fetch(FetchDescriptor<CategoryBudget>(
            predicate: #Predicate { $0.category == category }
        ))
        guard limit != (Self.resolveLimit(in: records, category: category, asOf: month) ?? 0) else { return false }
        if month < currentMonth {
            try setLimitForSingleMonth(limit, for: category, month: month, in: context)
        } else {
            try setLimit(limit, for: category, effectiveFrom: month, in: context)
        }
        return true
    }

    /// Clears category limit starting from the specified month via tombstone.
    @MainActor
    func endBudget(for category: String, asOf month: Int, in context: ModelContext) throws {
        let descriptor = FetchDescriptor<CategoryBudget>(
            predicate: #Predicate { $0.category == category }
        )
        let records = try context.fetch(descriptor)
        guard CategoryBudgetStore.resolveLimit(in: records, category: category, asOf: month) != nil else { return }
        try setLimit(0, for: category, effectiveFrom: month, in: context)
    }

    /// Exports budget CSV file for the affected month.
    @MainActor
    func exportBestEffort(month: Int, in context: ModelContext) {
        CSVFolderAccess.exportBestEffort(in: context) { folderURL in
            try SyncCoordinator().exportBudgetMonths([month], folderURL: folderURL, in: context)
        }
    }
}
