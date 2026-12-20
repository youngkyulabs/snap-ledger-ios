// swiftlint:disable force_unwrapping

import Foundation
import Testing
@testable import SnapLedger

/// Verifies that a date the model left empty, or gave without the text printing it, is read from the source text near the payment's amount.
@MainActor
struct ExtractionServiceSourceDateTests {
    private let today = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12))!

    private func normalizedDate(_ date: String, amount: Int, source: String) -> String? {
        FoundationModelsExtractionService.normalize(
            PaymentExtraction(transactions: [
                PaymentTransaction(date: date, amount: amount, merchant: "가맹점", category: "", items: []),
            ]),
            today: today,
            ocrText: source
        ).transactions.first?.date
    }

    @Test func fillsDottedDateOnTheAmountLine() {
        let source = "김민준 님, 현대 Z work 승인 \n15,200원 일시불, 11.24 19:02 \n토스페이 \n누적412,300원"
        #expect(normalizedDate("", amount: 15200, source: source) == "2026-11-24")
    }

    @Test func fillsDateOnTheLineBelowTheAmount() {
        let source = "강릉역 빵집\n6,000원\n김민준 님, 현대 Z work 승인 일시불, 11/15 12:30\n누적421,717원"
        #expect(normalizedDate("", amount: 6000, source: source) == "2026-11-15")
    }

    @Test func fillsKoreanMonthDayDate() {
        let source = "6,500원 일시불, 11월 20일\n교보문고"
        #expect(normalizedDate("", amount: 6500, source: source) == "2026-11-20")
    }

    @Test func pastDecemberDateSnapsToLastYear() {
        let source = "6,500원 일시불, 12/15 10:00\n교보문고"
        #expect(normalizedDate("", amount: 6500, source: source) == "2025-12-15")
    }

    @Test func picksTheDateNextToEachPaymentsAmount() {
        let source = "4,800원 일시불, 11/19 08:10\n메가커피\n누적312,300원\n\n\n23,000원 일시불, 11/18 13:40\n네이버페이"
        #expect(normalizedDate("", amount: 4800, source: source) == "2026-11-19")
        #expect(normalizedDate("", amount: 23000, source: source) == "2026-11-18")
    }

    @Test func fallsBackToTheTextsOnlyDate() {
        let source = "스타벅스 강남점\n11/03\n합계\n12,300원"
        #expect(normalizedDate("", amount: 12300, source: source) == "2026-11-03")
    }

    @Test func leavesDateEmptyWhenTextHoldsSeveralUnanchoredDates() {
        let source = "11/03 주문\n11/05 배송\n합계 12,300원"
        #expect(normalizedDate("", amount: 9900, source: source)?.isEmpty == true)
    }

    @Test func ignoresPercentagesAndUnitsNextToTheAmount() {
        let source = "+71,800원 (3.2%)\n최고 연 4.5%\n1.5L 생수"
        #expect(normalizedDate("", amount: 71800, source: source)?.isEmpty == true)
    }

    @Test func ignoresAPercentageAsTheTextsOnlyDate() {
        let source = "하늘 자유적금 최고 연 4.5 %\n예상 이자 1,234원"
        #expect(normalizedDate("", amount: 9900, source: source)?.isEmpty == true)
    }

    @Test func ignoresNumbersThatOnlyLookLikeDates() {
        for line in ["★4.9 (1,203)", "1.5 kg", "2.3 km", "2-3 인분", "역삼동 12-3", "결제 12.30", "할부 2/3 회차"] {
            let source = "가맹점\n9,900원\n\(line)"
            #expect(normalizedDate("", amount: 9900, source: source)?.isEmpty == true, "\(line)")
        }
    }

    @Test func leavesDateEmptyWhenTheAmountsLinesDisagree() {
        let source = "4,800원 일시불 11/24 08:10\n스타벅스\n4,800원 일시불 11/25 09:00\n메가커피"
        #expect(normalizedDate("", amount: 4800, source: source)?.isEmpty == true)
    }

    @Test func readsOnlyTheAmountLineWhenSeveralPaymentsCameBack() {
        let source = "스타벅스\n4,800원\n12/01 08:10\n이마트\n52,000원\n11/30 18:00"
        let out = FoundationModelsExtractionService.normalize(
            PaymentExtraction(transactions: [
                PaymentTransaction(date: "", amount: 4800, merchant: "스타벅스", category: "", items: []),
                PaymentTransaction(date: "", amount: 52000, merchant: "이마트", category: "", items: []),
            ]),
            today: today,
            ocrText: source
        )
        #expect(out.transactions.map(\.date) == ["", ""])
    }

    @Test func readsADottedDateBeforeAWeekday() {
        let source = "7,800원 일시불 승인\n서브웨이 판교점\n10.08 (목) 12:35"
        #expect(normalizedDate("", amount: 7800, source: source) == "2026-10-08")
    }

    @Test func replacesAModelDateTheTextNeverWrites() {
        let source = "6,000원 일시불, 11/15 12:30\n가맹점"
        #expect(normalizedDate("2026-11-14", amount: 6000, source: source) == "2026-11-15")
    }

    @Test func replacesTodayCopiedFromThePrompt() {
        let source = "[Web발신]\n신한카드(1234)승인 홍*동 12,500원 일시불 11/19 13:05 스타벅스 역삼점 누적 520,000원"
        #expect(normalizedDate("2026-12-02", amount: 12500, source: source) == "2026-11-19")
    }

    @Test func keepsAModelDateTheTextWritesInAnotherForm() {
        let source = "11/14 주문\n39,000원 결제 완료 11/16(월) 도착 예정"
        #expect(normalizedDate("2026-11-14", amount: 39000, source: source) == "2026-11-14")
    }

    @Test func keepsTheModelsDateWhenNoDateSitsBesideTheAmount() {
        let source = "토스페이 결제 완료\n12,000원 • 씨네Q 신도림\n지금\n아이폰 출시\n가격은 1,550,000원부터\n입력 2026.11.10 09:30"
        #expect(normalizedDate("2026-12-02", amount: 12000, source: source) == "2026-12-02")
    }

    @Test func replacesEachPaymentsDateFromItsOwnAmountLine() {
        let source = "스타벅스\n4,800원 승인 11/30 08:10\n이마트\n52,000원 승인 11/29 18:00"
        let out = FoundationModelsExtractionService.normalize(
            PaymentExtraction(transactions: [
                PaymentTransaction(date: "2026-12-02", amount: 4800, merchant: "스타벅스", category: "", items: []),
                PaymentTransaction(date: "2026-12-02", amount: 52000, merchant: "이마트", category: "", items: []),
            ]),
            today: today,
            ocrText: source
        )
        #expect(out.transactions.map(\.date) == ["2026-11-30", "2026-11-29"])
    }

    @Test(arguments: [
        "CGV 용산아이파크몰\n토스페이 결제 완료 24,000원\n12/24(목) 19:30 | 3관 | 2매",
        "주문 완료\n24,000원 결제\n12/04(금) 도착 예정",
        "현대카드 승인\n24,000원 할부 2/3",
    ])
    func keepsTheModelsDateWhenTheDateBesideTheAmountIsNotAPastPayment(source: String) {
        #expect(normalizedDate("2026-12-02", amount: 24000, source: source) == "2026-12-02")
    }

    @Test func keepsTheModelsDateWhenTheLineBelowIsAnotherPayment() {
        let source = "토스\n4,800원 결제 완료\n이마트 52,000원 승인 11/30 18:00"
        #expect(normalizedDate("2026-12-02", amount: 4800, source: source) == "2026-12-02")
    }

    @Test func readsTheDateBelowARunningTotal() {
        let source = "KB국민카드 승인\n8,900원 일시불\n11/30 09:10 누적1,234,560원\n이디야커피"
        #expect(normalizedDate("2026-12-02", amount: 8900, source: source) == "2026-11-30")
    }

    @Test func replacesTodayWithLastYearsDateAcrossNewYear() {
        let newYear = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
        let out = FoundationModelsExtractionService.normalize(
            PaymentExtraction(transactions: [
                PaymentTransaction(date: "2027-01-01", amount: 12500, merchant: "스타벅스", category: "", items: []),
            ]),
            today: newYear,
            ocrText: "신한카드 승인 12,500원 일시불 12/31 23:59 스타벅스"
        )
        #expect(out.transactions.first?.date == "2026-12-31")
    }

    @Test(arguments: ["10/8 결제", "10.08", "10월 8일", "2026-10-08", "10 / 08"])
    func monthDayIsWritten(text: String) {
        #expect(FoundationModelsExtractionService.monthDayIsWritten("2026-10-08", in: text))
    }

    @Test(arguments: ["10/80", "110/8", "10/18", "8/10", "1008"])
    func monthDayIsNotWritten(text: String) {
        #expect(FoundationModelsExtractionService.monthDayIsWritten("2026-10-08", in: text) == false)
    }

    @Test func leavesDateEmptyWhenTextHasNoDate() {
        let source = "김민준 님, 현대 Z work 승인 \n8,640원 일시불 \n네이버페이"
        #expect(normalizedDate("", amount: 8640, source: source)?.isEmpty == true)
    }
}
