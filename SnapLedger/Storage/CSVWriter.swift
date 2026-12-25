import Foundation

struct SavedRow: Equatable, Sendable {
    let date: Date
    let description: String
    let category: String?
    let amount: Int
    let note: String?

    init(
        date: Date,
        description: String,
        category: String? = nil,
        amount: Int,
        note: String? = nil
    ) {
        self.date = date
        self.description = description
        self.category = category
        self.amount = amount
        self.note = note
    }
}

struct CSVWriter {
    let folder: URL
    let calendar: Calendar

    init(folder: URL, calendar: Calendar = .current) {
        self.folder = folder
        self.calendar = calendar
    }

    func replaceMonth(monthKey key: Int, rows: [SavedRow]) throws {
        try ExportFolderFiles.replaceCSV(
            at: folder.appendingPathComponent(Self.filename(forMonthKey: key)),
            header: "날짜,설명,카테고리,금액,메모",
            lines: rows.map(csvLine)
        )
    }

    static func filename(forMonthKey key: Int) -> String {
        "expenses-\(MonthKey.fileText(key)).csv"
    }

    private func dayText(for date: Date) -> String {
        "\(MonthKey.fileText(MonthKey.of(date, calendar: calendar)))-\(calendar.component(.day, from: date).zeroPadded(2))"
    }

    private func csvLine(_ row: SavedRow) -> String {
        [
            dayText(for: row.date),
            CSVField.escape(row.description),
            CSVField.escape(row.category ?? ""),
            String(row.amount),
            CSVField.escape(row.note ?? ""),
        ].joined(separator: ",")
    }
}
