import Testing
@testable import SnapLedger

@MainActor
struct CSVRowLabelTests {
    private let header = ["날짜", "설명", "카테고리", "금액", "메모"]

    @Test(arguments: [
        (["2026-05-17", "스타벅스", "카페", "5500", "라떼"], "2026-05-17, 스타벅스, 카페, 5,500원, 라떼"),
        (["2026-05-17", "스타벅스", "", "5500", ""], "2026-05-17, 스타벅스, 5,500원"),
        (["2026-05-17", "스타벅스"], "2026-05-17, 스타벅스"),
        (["", "", "", "", ""], "빈 행"),
        ([""], "빈 행"),
    ])
    func namesTheRowByItsValues(row: [String], expected: String) {
        #expect(CSVFileView.rowLabel(row, header: header) == expected)
    }
}
