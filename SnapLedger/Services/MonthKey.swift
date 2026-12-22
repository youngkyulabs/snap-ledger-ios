import Foundation

/// Calendar months as integer keys (YYYYMM), the form every model and screen uses.
nonisolated enum MonthKey {
    static func of(_ date: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.year, .month], from: date).monthKey
    }

    /// First instant of the month.
    static func start(of key: Int, calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: key / 100, month: key % 100, day: 1)) ?? Date()
    }

    static func next(_ key: Int) -> Int {
        key % 100 >= 12 ? (key / 100 + 1) * 100 + 1 : key + 1
    }

    static func previous(_ key: Int) -> Int {
        key % 100 <= 1 ? (key / 100 - 1) * 100 + 12 : key - 1
    }

    /// "2026-05", as export file names spell it.
    static func fileText(_ key: Int) -> String {
        "\((key / 100).zeroPadded(4))-\((key % 100).zeroPadded(2))"
    }

    /// "2026년 5월"
    static func label(_ key: Int) -> String {
        "\(key / 100)년 \(key % 100)월"
    }
}

extension DateComponents {
    /// Integer key (YYYYMM) of the year and month held here.
    nonisolated var monthKey: Int { (year ?? 0) * 100 + (month ?? 0) }
}
