import Foundation
import SwiftData

@MainActor
extension SyncCoordinator {
    func exportReconciliationMonths(_ keys: [Int], folderURL: URL, in context: ModelContext) throws {
        let writer = ReconciliationCSVWriter(folder: folderURL)
        let store = ReconciliationStore()
        for key in keys {
            try writer.replaceMonth(monthKey: key, rows: try store.rows(for: key, in: context))
        }
    }

    func reconciliationMonthKeys(in context: ModelContext) throws -> Set<Int> {
        var keys = Set(try context.fetch(FetchDescriptor<MonthlyReconciliation>()).map(\.monthKey))
        keys.formUnion(try context.fetch(FetchDescriptor<AccountMonthlyBalance>()).map(\.monthKey))
        keys.formUnion(try context.fetch(FetchDescriptor<CashAdjustment>()).map(\.monthKey))
        keys.formUnion(try context.fetch(FetchDescriptor<SavingsItem>()).map(\.monthKey))
        keys.formUnion(try context.fetch(FetchDescriptor<CardUsageItem>()).map(\.monthKey))
        keys.formUnion(try context.fetch(FetchDescriptor<IncomeItem>()).map(\.monthKey))
        return keys
    }
}
