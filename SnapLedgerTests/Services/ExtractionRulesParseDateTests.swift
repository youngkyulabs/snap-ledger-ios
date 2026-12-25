import Foundation
import Testing
@testable import SnapLedger

@MainActor
struct ExtractionRulesParseDateTests {
    @Test(arguments: ["Asia/Seoul", "America/Los_Angeles", "Pacific/Kiritimati", "UTC"])
    func extractedDateStaysOnItsDayInEveryTimeZone(identifier: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: identifier))
        let date = try #require(ExtractionRules.parseDate("2026-12-01", calendar: calendar))
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        #expect(parts.year == 2026)
        #expect(parts.month == 12)
        #expect(parts.day == 1)
    }

    @Test(arguments: ["", "날짜 없음", "2026-02-30", "2026-13-01"])
    func textThatIsNotADateGivesNil(raw: String) {
        #expect(ExtractionRules.parseDate(raw) == nil)
    }
}
