import Foundation

struct BudgetCSVRow: Equatable, Sendable {
    let category: String
    let limit: Int
}

struct BudgetCSVWriter {
    let folder: URL

    func replaceMonth(monthKey key: Int, rows: [BudgetCSVRow]) throws {
        try ExportFolderFiles.replaceCSV(
            at: folder.appendingPathComponent(Self.filename(forMonthKey: key)),
            header: "카테고리,한도",
            lines: rows.map(csvLine)
        )
    }

    static func filename(forMonthKey key: Int) -> String {
        "budgets-\(MonthKey.fileText(key)).csv"
    }

    private func csvLine(_ row: BudgetCSVRow) -> String {
        [CSVField.escape(row.category), String(row.limit)].joined(separator: ",")
    }
}
