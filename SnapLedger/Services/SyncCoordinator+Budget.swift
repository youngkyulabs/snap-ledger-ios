import Foundation
import SwiftData

@MainActor
extension SyncCoordinator {
    /// Rewrites budget CSV files for the given months, removing a file when that month has no effective limit.
    func exportBudgetMonths(_ keys: [Int], folderURL: URL, in context: ModelContext) throws {
        let writer = BudgetCSVWriter(folder: folderURL)
        let budgets = try context.fetch(FetchDescriptor<CategoryBudget>())
        let presets = try context.fetch(FetchDescriptor<AppSettings>())
            .first?.categoryPresets ?? AppSettings.defaultPresets
        for key in keys {
            let rows = CategoryBudgetStore.resolveAll(
                in: budgets,
                asOf: key,
                presets: presets
            )
            try writer.replaceMonth(monthKey: key, rows: rows)
        }
    }

    /// Computes all month keys that have active budget limits.
    func budgetMonthKeys(
        asOf current: Int = MonthKey.of(Date()),
        in context: ModelContext
    ) throws -> Set<Int> {
        let budgets = try context.fetch(FetchDescriptor<CategoryBudget>())
        guard let earliest = budgets.map({ $0.effectiveFrom }).min() else { return [] }
        let presets = try context.fetch(FetchDescriptor<AppSettings>())
            .first?.categoryPresets ?? AppSettings.defaultPresets
        var keys: Set<Int> = []
        var month = earliest
        while month <= current {
            if !CategoryBudgetStore.resolveAll(in: budgets, asOf: month, presets: presets).isEmpty {
                keys.insert(month)
            }
            month = MonthKey.next(month)
        }
        return keys
    }
}
