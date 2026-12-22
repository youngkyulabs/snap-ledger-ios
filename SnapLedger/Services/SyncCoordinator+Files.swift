import Foundation

extension SyncCoordinator {
    /// Months that have data, per export kind.
    nonisolated struct ExportMonths: Equatable {
        var expenses: Set<Int> = []
        var reconciliations: Set<Int> = []
        var budgets: Set<Int> = []
    }

    /// Monthly export files whose month has no data; a kind with no data at all is left alone, since an unsynced store looks empty.
    nonisolated static func staleExportNames(_ names: [String], months: ExportMonths) -> [String] {
        names.filter { name in
            guard let match = name.wholeMatch(of: /(expenses|reconciliations|budgets)-([0-9]{4}-[0-9]{2})\.csv/) else {
                return false
            }
            let kept = switch match.output.1 {
            case "expenses": months.expenses
            case "reconciliations": months.reconciliations
            default: months.budgets
            }
            return !kept.isEmpty && !kept.contains { MonthKey.fileText($0) == match.output.2 }
        }
    }
}
