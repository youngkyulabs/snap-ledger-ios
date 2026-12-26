import Foundation
import Testing
@testable import SnapLedger

@Suite
struct ExtractionServiceBankNoticeTests {
    @Test func instructionsListSanitizedCategories() {
        let text = FoundationModelsExtractionService.bankNoticeInstructions(
            customGuide: "", categories: ["주거\n공과금", "보험"]
        )
        #expect(text.contains("주거 공과금, 보험"))
        #expect(!text.contains("사용자 가이드"))
    }

    @Test func instructionsWithoutCategoriesAskForNone() {
        let text = FoundationModelsExtractionService.bankNoticeInstructions(customGuide: "", categories: [])
        #expect(text.contains("category: 항상 빈 문자열"))
    }

    @Test func customGuideComesLast() {
        let text = FoundationModelsExtractionService.bankNoticeInstructions(
            customGuide: " 김영희는 월세 ", categories: ["주거"]
        )
        #expect(text.hasSuffix("김영희는 월세"))
    }

    private func extraction(kind: BankNoticeKind) -> PaymentExtraction {
        BankNotice(payee: " 넷플릭스 ", amount: 17_000, kind: kind, category: "구독").extraction(date: "2026-12-24")
    }

    @Test func spendingBecomesOneTransaction() {
        #expect(extraction(kind: .spending).transactions == [
            PaymentTransaction(date: "2026-12-24", amount: 17_000, merchant: "넷플릭스", category: "구독", items: []),
        ])
    }

    @Test(arguments: [("대출이자", ""), ("영어나학원", ""), ("영어나라 학원", "영어나라 학원"), ("김영희 월세", "김영희 월세")])
    func payeeMissingFromTheNoticeIsLeftEmpty(payee: String, expected: String) {
        let text = "출금 50,000원\n영어나라학원\n김영희 (월세)"
        #expect(FoundationModelsExtractionService.printedPayee(payee, in: text) == expected)
    }

    @Test(arguments: [BankNoticeKind.deposit, .cardBill, .ownMoney, .notMoved])
    func otherKindsBecomeNothing(kind: BankNoticeKind) {
        #expect(extraction(kind: kind).transactions.isEmpty)
    }
}
