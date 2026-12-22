import Foundation
import Testing
@testable import SnapLedger

struct MonthKeyTests {
    @Test(arguments: [(202_612, 202_701), (202_601, 202_602)])
    func nextAndPreviousCrossTheYear(month: Int, following: Int) {
        #expect(MonthKey.next(month) == following)
        #expect(MonthKey.previous(following) == month)
    }

    @Test func startRoundTripsToTheSameKey() {
        for month in [202_601, 202_612] {
            #expect(MonthKey.of(MonthKey.start(of: month)) == month)
        }
    }

    @Test func textForms() {
        #expect(MonthKey.fileText(202_605) == "2026-05")
        #expect(MonthKey.label(202_605) == "2026년 5월")
    }

    @Test func dateComponentsWithoutMonthGiveYearOnly() {
        #expect(DateComponents(year: 2026, month: 5).monthKey == 202_605)
        #expect(DateComponents().monthKey == 0)
    }
}
