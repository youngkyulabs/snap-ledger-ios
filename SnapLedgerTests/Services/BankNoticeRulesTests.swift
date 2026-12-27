import Foundation
import Testing
@testable import SnapLedger

@Suite
struct BankNoticeRulesTests {
    // MARK: - Routing

    @Test(arguments: [
        "[KB]12/24 09:10\n498125****8895\n한빛아파트관리비\n자동이체출금182,000\n잔액 1,284,500\n1644-9999",
        "500,000원을 보냈어요\n토스뱅크 통장 → 김영희 (월세)",
        "하나은행 입금알림\n12/20 02:10 입금 2,310원\n예금이자\n거래후잔액 1,498,310원",
        "토스뱅크\n모레 보험료 132,000원이 빠져나가요.",
        "출금 100,000원\n김영희\n수수료 500원\n잔액 1,120,000원",
        // The account number sits right before the balance.
        "[신한은행] 출금 안내\nLG유플러스 75,900원 출금\n110-***-654321 잔액 418,200원",
    ])
    func bankNoticesAreRecognized(text: String) {
        #expect(BankNoticeRules.isBankNotice(text))
    }

    @Test(arguments: [
        // Card approvals, one of them from a check card that prints the account balance.
        "[Web발신]\n신한카드(1234)승인 홍*동 38,000원 일시불 12/23 19:05 한우마을 누적1,120,000원",
        "우리카드 체크승인\n4,500원 출금\n스타벅스",
        // The account name alone names no movement.
        "입출금통장\n카드 결제 4,800원\n세븐일레븐",
        // Everyday verbs that move no money.
        "주문을 받았어요\n치킨 21,000원 결제 완료",
        "택배를 보냈어요\n운임 4,000원",
        // A shop confirming a bank transfer is a purchase.
        "무통장입금이 확인되었습니다\n결제금액 35,000원",
        "[하늘상점] 입금 확인 완료\n주문금액 35,000원",
        "[하늘상점] 입금이 확인되었습니다\n결제금액 35,000원",
    ])
    func otherTextKeepsTheCardPath(text: String) {
        #expect(!BankNoticeRules.isBankNotice(text))
    }

    @Test func severalNoticesPastedTogetherKeepTheCardPath() {
        // The bank path reads one payment, so the others would be lost.
        let text = "출금 33,000원\n한국전력공사\n잔액 640,000원\n출금 17,000원\n넷플릭스\n잔액 623,000원"
        #expect(!BankNoticeRules.isBankNotice(text))
    }

    @Test func twoNoticesOfTheSameAmountKeepTheCardPath() {
        let text = "12/22 출금 17,000원\n넷플릭스\n잔액 640,000원\n12/24 출금 17,000원\n멜론\n잔액 623,000원"
        #expect(!BankNoticeRules.isBankNotice(text))
    }

    @Test func amountOfTheNextDebitIsNotASecondNotice() {
        let text = "보험료 52,000원 출금\n삼성화재\n다음 달 출금 예정 금액 53,000원"
        #expect(BankNoticeRules.isBankNotice(text))
        #expect(BankNoticeRules.movedAmount(in: text) == 52_000)
    }

    @Test func longTextKeepsTheCardPath() {
        let text = "출금 33,000원 한국전력공사\n" + String(repeating: "가", count: BankNoticeRules.maxNoticeLength)
        #expect(!BankNoticeRules.isBankNotice(text))
    }

    // MARK: - Amount

    @Test(arguments: [
        ("출금 100,000원\n김영희\n수수료 500원\n잔액 1,120,000원", 100_000),
        ("자동이체출금57,640\n잔액 902,110", 57_640),
        ("LG유플러스 75,900원 출금\n110-***-654321 잔액 418,200원", 75_900),
    ])
    func movedAmountSkipsFeesAndBalances(text: String, expected: Int) {
        #expect(BankNoticeRules.movedAmount(in: text) == expected)
    }

    @Test func movedAmountIsNilWithoutAnAmount() {
        #expect(BankNoticeRules.movedAmount(in: "넷플릭스 자동이체 출금\n잔액 5,000원") == nil)
    }

    // MARK: - Notices without new spending

    @Test(arguments: [
        "입금 50,000원\n김민수 → 내 입출금통장(1234)\n잔액 1,170,000원",
        "토스뱅크\n윤서아님에게 12,000원을 받았어요",
        "신한은행\n신한카드 결제대금 734,100원 출금",
        "하나은행 출금알림\n12/23 08:00 출금 918,000원\nBC카드결제\n거래후잔액 1,227,000원",
        "[KB]12/25 7:10\n498125****8895\n현대카드\nFBS출금842,300\n잔액 442,200",
        "출금 615,200원\n입출금통장(1234) → 삼성카드\n잔액 504,800원",
        "농협 출금300,000원\n정기적금\n잔액570,120원",
        "200,000원을 옮겼어요\n토스뱅크 통장 → 내 비상금 통장",
        "NH농협은행\n출금 500,000원 | 한국투자증권 내계좌",
        "자동이체 예정\n내일 관리비 182,000원이 출금될 예정이에요.",
        "자동이체 안내\n통신요금 69,800원이 출금되지 않았어요.",
        "잔액 부족으로 자동이체를 처리하지 못했어요\n멜론정기결제 14,900원",
        "하나은행\n출금취소 17,000원\n넷플릭스",
        "넷플릭스 17,000원 출금이 취소되었습니다.",
        "자동이체 안내\n다음 주 보험료 52,000원이 출금될 예정이에요.",
        "출금 300,000원\n입출금통장(1234) → 비상금통장(5678)",
        "100,000원을 옮겼어요\n세이프박스 → 내 입출금통장(1234)",
    ])
    func noticesWithoutSpendingAreDropped(text: String) {
        #expect(BankNoticeRules.holdsNoSpending(text))
    }

    @Test(arguments: [
        "출금 89,000원\n입출금통장(1234) → 삼성화재보험\n잔액 1,120,000원",
        // The next due date, a fraud warning and the source account do not cancel the withdrawal.
        "출금 39,900원\n코웨이렌탈\n다음 출금 예정일 1/24",
        "출금 39,900원\n코웨이렌탈\n본인이 신청하지 않았다면 고객센터로 연락해 주세요.",
        "내 계좌에서 50,000원을 보냈어요\n김영희",
        "내 계좌(1234) → 김영희\n50,000원 이체",
        "케이뱅크\n체크카드결제 4,500원 출금\n스타벅스",
        "카카오뱅크\n비상금대출이자 12,300원 출금",
        // Savings that the money leaves from.
        "50,000원을 보냈어요\n내 비상금 통장 → 김영희",
        "출금 33,000원\n세이프박스 → 한국전력공사\n잔액 640,000원",
        "비상금 통장에서 50,000원을 보냈어요\n김영희",
        "출금 50,000원\n김영희 | 비상금통장(1234)",
        // "예정", "부족" and "적금" inside other words or about something else.
        "출금 39,900원\n코웨이렌탈\n다음 출금 예정: 1/24",
        "보험료 52,000원 출금\n삼성화재\n다음 달 출금 예정 금액 52,000원",
        "계좌이체 결제완료 35,000원\n무신사\n12/28 도착 예정",
        "출금 12,000원\n마포구 부족발\n잔액 5,000원",
        "케이뱅크\n카드 결제 4,500원 출금\n스타벅스\n누적금액 210,000원",
        // A card payment at a shop is not a card bill.
        "[KB]12/24 12:10\n498125****8895\n스타벅스\n카드결제출금4,500\n잔액 442,200",
    ])
    func spendingIsKept(text: String) {
        #expect(!BankNoticeRules.holdsNoSpending(text))
    }

    // MARK: - Source account

    @Test(arguments: [
        ("50,000원을 보냈어요\n내 비상금 통장 → 김영희", "50,000원을 보냈어요\n→ 김영희"),
        ("출금 50,000원\n김영희 | 비상금통장(1234)", "출금 50,000원\n김영희 | "),
        // Savings the money goes to, and an everyday account, stay.
        ("출금 300,000원\n입출금통장(1234) → 비상금통장", "출금 300,000원\n입출금통장(1234) → 비상금통장"),
    ])
    func onlyASavingsSourceIsRemoved(text: String, expected: String) {
        #expect(BankNoticeRules.withoutSourceAccount(text) == expected)
    }

    // MARK: - Next due date

    @Test(arguments: [
        ("출금 39,900원\n코웨이렌탈\n다음 출금 예정일 1/24", "출금 39,900원\n코웨이렌탈\n"),
        ("출금 39,900원\n다음 예정일: 1월 24일\n코웨이렌탈", "출금 39,900원\n\n코웨이렌탈"),
        ("출금 39,900원\n코웨이렌탈\n다음 출금 예정: 1/24", "출금 39,900원\n코웨이렌탈\n"),
        // The debit the notice is about is itself ahead.
        ("다음 주 보험료 52,000원이 출금될 예정이에요.", "다음 주 보험료 52,000원이 출금될 예정이에요."),
        // Without "다음" the date is this debit's own, still ahead.
        ("보험료 52,000원 출금 예정일 1/24", "보험료 52,000원 출금 예정일 1/24"),
    ])
    func onlyTheNextDueDateIsRemoved(text: String, expected: String) {
        #expect(BankNoticeRules.withoutNextDueDate(text) == expected)
    }

    // MARK: - Printed date

    private func date(in text: String) throws -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12)))
        return BankNoticeRules.date(in: text, today: today, calendar: calendar)
    }

    @Test(arguments: [
        ("[KB]12/24 09:10\n출금 5,000원", "2026-12-24"),
        ("하나,12/24,11:05\n출금17,000원", "2026-12-24"),
        ("[IBK기업]\n2026/12/20 09:00\n출금 120,000원", "2026-12-20"),
        ("2025.12.24 07:30\n출금 75,900원", "2025-12-24"),
        ("14,900원 출금\n12월 24일 10:00", "2026-12-24"),
        ("2026-12-20 14:00\n출금 33,000원", "2026-12-20"),
        ("2025년 12월 20일\n출금 33,000원", "2025-12-20"),
        ("12/24 출금 312,000원\n대출원리금 3/12회차", "2026-12-24"),
        ("12/24 출금 39,900원\n다음 출금 예정일: 1월 24일", "2026-12-24"),
        ("주택담보대출이자 498,120원이 12/24 출금되었습니다.", "2026-12-24"),
    ])
    func printedDateIsRead(text: String, expected: String) throws {
        #expect(try date(in: text) == expected)
    }

    @Test func yearlessDateAheadOfTodayIsLastYears() throws {
        let calendar = Calendar.current
        let today = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 12)))
        #expect(BankNoticeRules.date(in: "12/31 출금 5,000원", today: today) == "2026-12-31")
    }

    @Test(arguments: [
        "출금 89,000원\n삼성화재보험",
        "대출이자 312,450원 출금\n금리 4.5%",
        "대출원리금 3/12회차\n312,000원 출금",
        "12/24 출금 39,900원\n12/25 정산",
        "계좌이체 결제완료 35,000원\n무신사\n12/28 도착 예정",
        "출금 39,900원\n코웨이렌탈\n다음 출금 예정일 1/24",
    ])
    func missingOrUnclearDateStaysEmpty(text: String) throws {
        #expect(try date(in: text).isEmpty)
    }
}
