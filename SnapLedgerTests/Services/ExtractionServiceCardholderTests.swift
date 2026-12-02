import Foundation
import Testing
@testable import SnapLedger

/// Verifies that the cardholder's name and card product on a notification's greeting line are not kept as the merchant.
@MainActor
struct ExtractionServiceCardholderTests {
    private let notification = "김민준 님, 현대 Z work 승인 \n8,640원 일시불, 12/2 20:27 \n네이버페이 \n누적867,767원"

    private func normalizedMerchant(_ merchant: String, source: String, items: [PaymentLineItem] = []) -> String? {
        FoundationModelsExtractionService.normalize(
            PaymentExtraction(transactions: [
                PaymentTransaction(date: "2026-12-02", amount: 8640, merchant: merchant, category: "", items: items),
            ]),
            ocrText: source
        ).transactions.first?.merchant
    }

    @Test func clearsCardholderName() {
        for merchant in ["김민준", "김민준 님", "김민준님"] {
            #expect(normalizedMerchant(merchant, source: notification)?.isEmpty == true, "\(merchant)")
        }
    }

    @Test func clearsMaskedCardholderName() {
        let masked = notification.replacingOccurrences(of: "김민준", with: "김*준")
        for merchant in ["김준님", "김*준"] {
            #expect(normalizedMerchant(merchant, source: masked)?.isEmpty == true, "\(merchant)")
        }
    }

    @Test func clearsCardProductBetweenGreetingAndApproval() {
        #expect(normalizedMerchant("현대 Z work", source: notification)?.isEmpty == true)
    }

    @Test func clearsCardholderWhenGreetingHasNoComma() {
        let source = "김민준 님 현대 Z work 승인\n8,640원 일시불 12/2 20:27\n네이버페이"
        #expect(normalizedMerchant("김민준", source: source)?.isEmpty == true)
        #expect(normalizedMerchant("현대 Z work", source: source)?.isEmpty == true)
    }

    @Test func keepsTransferRecipient() {
        let source = "김민지님에게\n30,000원을 보냈어요\n받는 분\n김민지"
        #expect(normalizedMerchant("김민지", source: source) == "김민지")
    }

    @Test func keepsRecipientNamedOnATransferScreen() {
        let source = "이체 완료\n받는 분 박서연 님\n30,000원\n2026.11.24 12:30"
        #expect(normalizedMerchant("박서연", source: source) == "박서연")
    }

    @Test func keepsMerchantPrintedOnItsOwnLine() {
        #expect(normalizedMerchant("네이버페이", source: notification) == "네이버페이")
    }

    @Test func keepsMerchantWhenTextHasNoGreeting() {
        let source = "현대카드 승인\n12,000원 일시불 11/24 12:30\n스타벅스 강남점"
        #expect(normalizedMerchant("스타벅스 강남점", source: source) == "스타벅스 강남점")
    }

    @Test func movesLoneItemUpWhenMerchantIsCardholder() {
        let source = "김민준 님, 현대 Z work 승인 \n4,800원 일시불, 11/19 08:10 \n메가커피 \n누적312,300원"
        let item = PaymentLineItem(name: "메가커피", amount: 8640)
        #expect(normalizedMerchant("김민준 님", source: source, items: [item]) == "메가커피")
    }
}
