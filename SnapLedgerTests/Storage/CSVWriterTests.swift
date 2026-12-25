// swiftlint:disable force_unwrapping

import Foundation
import Testing
@testable import SnapLedger

@MainActor
struct CSVWriterTests {
    let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    private func makeTempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CSVWriterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var comps = DateComponents(); comps.year = y; comps.month = m; comps.day = d
        return utcCalendar.date(from: comps)!
    }

    @Test func writesBOMAndHeader() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 17), description: "스타벅스", category: "카페", amount: 5000),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let data = try Data(contentsOf: file)
        let utf8BOM = Data([0xEF, 0xBB, 0xBF])
        #expect(data.starts(with: utf8BOM))

        let content = String(data: data, encoding: .utf8) ?? ""
        let stripped = content.hasPrefix("\u{FEFF}") ? String(content.dropFirst()) : content
        #expect(stripped.hasPrefix("날짜,설명,카테고리,금액,메모\n"))
        #expect(stripped.contains("2026-05-17,스타벅스,카페,5000,"))
    }

    @Test func writesNoteColumnWhenPresent() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 17), description: "스타벅스", category: "카페", amount: 5000, note: "출장 경비"),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let content = try String(contentsOf: file, encoding: .utf8)
        #expect(content.contains("2026-05-17,스타벅스,카페,5000,출장 경비"))
    }

    @Test func escapesNoteWithCommaQuoteAndNewline() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 17), description: "A", amount: 1000, note: "줄1\n줄2, \"인용\""),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let content = try String(contentsOf: file, encoding: .utf8)
        #expect(content.contains("\"줄1\n줄2, \"\"인용\"\"\""))
    }

    @Test func escapesCommaQuoteAndNewline() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 17), description: "Tom\"s, Cafe", amount: 1),
            SavedRow(date: date(2026, 5, 17), description: "line\nbreak", amount: 2),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let content = try String(contentsOf: file, encoding: .utf8)
        #expect(content.contains("\"Tom\"\"s, Cafe\""))
        #expect(content.contains("\"line\nbreak\""))
    }

    @Test func nilCategoryRendersAsEmpty() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 17), description: "A", category: nil, amount: 100),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let content = try String(contentsOf: file, encoding: .utf8)
        #expect(content.contains("2026-05-17,A,,100"))
    }

    @Test func escapesKoreanWithQuoteCommaAndNewline() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 17), description: "이마트 \"스타벅스\", 강남\n2호점", category: "카페", amount: 7500),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let content = try String(contentsOf: file, encoding: .utf8)
        #expect(content.contains("\"이마트 \"\"스타벅스\"\", 강남\n2호점\""))
        #expect(content.contains(",카페,7500"))
    }

    @Test func replaceMonthRewritesFromScratchWithHeader() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)

        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 1), description: "A", amount: 100),
            SavedRow(date: date(2026, 5, 2), description: "B", amount: 200),
            SavedRow(date: date(2026, 5, 3), description: "C", amount: 300),
        ])

        try writer.replaceMonth(monthKey: 202_605, rows: [
            SavedRow(date: date(2026, 5, 1), description: "A", amount: 100),
            SavedRow(date: date(2026, 5, 2), description: "B-수정", category: "식비", amount: 250),
        ])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        let data = try Data(contentsOf: file)
        let utf8BOM = Data([0xEF, 0xBB, 0xBF])
        #expect(data.starts(with: utf8BOM))

        let content = try String(contentsOf: file, encoding: .utf8)
        let headerCount = content.components(separatedBy: "날짜,설명,카테고리,금액").count - 1
        #expect(headerCount == 1)
        #expect(content.contains("2026-05-01,A,,100"))
        #expect(content.contains("2026-05-02,B-수정,식비,250"))
        #expect(!content.contains(",C,"))
        #expect(!content.contains(",300"))
    }

    @Test func replaceMonthWithEmptyRowsDeletesFile() throws {
        let folder = try makeTempFolder()
        let writer = CSVWriter(folder: folder, calendar: utcCalendar)
        try writer.replaceMonth(monthKey: 202_605, rows: [SavedRow(date: date(2026, 5, 1), description: "A", amount: 100)])

        try writer.replaceMonth(monthKey: 202_605, rows: [])

        let file = folder.appendingPathComponent("expenses-2026-05.csv")
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func filenameSpellsTheMonth() {
        #expect(CSVWriter.filename(forMonthKey: 202_605) == "expenses-2026-05.csv")
        #expect(CSVWriter.filename(forMonthKey: 202_612) == "expenses-2026-12.csv")
    }
}
