import Foundation
import Testing
@testable import SnapLedger

@MainActor
struct CandidateHeuristicsTests {
    @Test func amountsExtractsBasicAmounts() {
        let ocr = "투썸플레이스 / 5,000원 일시불, 5/18 19:56 / 합계 10,700원"
        #expect(CandidateHeuristics.amounts(from: ocr) == [5000, 10700])
    }

    @Test func amountsExcludesAccumulatedLine() {
        let ocr = "현대카드\n5,000원 일시불\n투썸플레이스\n누적530,248원"
        #expect(CandidateHeuristics.amounts(from: ocr) == [5000])
    }

    @Test func amountsExcludesVATAndTax() {
        let ocr = "총액 10,700  부가세 973  과세물품가액 9,727  결제금액 10,700"
        #expect(CandidateHeuristics.amounts(from: ocr) == [10700])
    }

    @Test func amountsExcludesZero() {
        #expect(CandidateHeuristics.amounts(from: "0원 결제 5,000원 일시불") == [5000])
    }

    @Test func amountsCapsAtFive() {
        let ocr = (1...8).map { "\($0 * 1000)원" }.joined(separator: " / ")
        #expect(CandidateHeuristics.amounts(from: ocr).count == 5)
    }

    // MARK: - merchants

    @Test func merchantsExcludesCardIssuer() {
        let ocr = "현대카드\n5,000원 일시불, 5/18 19:56\n투썸플레이스강남자곡점\n누적530,248원"
        #expect(CandidateHeuristics.merchants(from: ocr) == ["투썸플레이스강남자곡점"])
    }

    @Test func merchantsExcludesAmountAndDateLines() {
        let ocr = "투썸플레이스\n2026/05/16 20:38\n5,700원\n총액 10,700"
        #expect(CandidateHeuristics.merchants(from: ocr) == ["투썸플레이스"])
    }

    @Test func merchantsExcludesBookkeepingKeywords() {
        let ocr = """
        A TWOSOME PLACE
        POS:01-030803405
        주문번호 901
        캐셔 홍길동
        [네이버페이 카드]
        승인
        """
        #expect(CandidateHeuristics.merchants(from: ocr) == ["A TWOSOME PLACE"])
    }

    @Test func merchantsCapsAtFive() {
        let ocr = (1...8).map { "매장이름\($0)점" }.joined(separator: "\n")
        #expect(CandidateHeuristics.merchants(from: ocr).count == 5)
    }

    // MARK: - enrich

    @Test func enrichMergesFMBestWithHeuristics() {
        let extraction = PaymentExtraction(transactions: [
            PaymentTransaction(
                date: "2026-05-18", amount: 5000, merchant: "투썸플레이스강남자곡점",
                category: "", items: []
            ),
        ])
        let ocr = "현대카드\n5,000원 일시불, 5/18 19:56\n투썸플레이스강남자곡점\n누적530,248원"
        let enriched = CandidateHeuristics.enrich(extraction, ocrText: ocr)
        #expect(enriched.count == 1)
        #expect(enriched[0].base.merchant == "투썸플레이스강남자곡점")
        #expect(enriched[0].merchantCandidates.first == "투썸플레이스강남자곡점")
        #expect(enriched[0].amountCandidates.first == 5000)
    }

    @Test func enrichDedupsBestIntoCandidates() {
        let extraction = PaymentExtraction(transactions: [
            PaymentTransaction(
                date: "2026-05-18", amount: 10000, merchant: "스타벅스",
                category: "", items: []
            ),
        ])
        let ocr = "스타벅스\n10,000원\n부가세 909"
        let enriched = CandidateHeuristics.enrich(extraction, ocrText: ocr)
        #expect(enriched[0].merchantCandidates.filter { $0 == "스타벅스" }.count == 1)
        #expect(enriched[0].amountCandidates.filter { $0 == 10000 }.count == 1)
    }

    @Test func enrichSkipsBestWhenEmptyOrZero() {
        let extraction = PaymentExtraction(transactions: [
            PaymentTransaction(
                date: "2026-05-18", amount: 0, merchant: "",
                category: "", items: []
            ),
        ])
        let ocr = "투썸플레이스\n5,000원 일시불"
        let enriched = CandidateHeuristics.enrich(extraction, ocrText: ocr)
        #expect(enriched[0].merchantCandidates == ["투썸플레이스"])
        #expect(enriched[0].amountCandidates == [5000])
    }

    // MARK: - payment signal gate

    @Test func paymentSignalDetectedFromKRWAmount() {
        #expect(CandidateHeuristics.hasPaymentSignal("투썸플레이스 5,000원 일시불"))
    }

    @Test func paymentSignalDetectedFromCommaThousands() {
        #expect(CandidateHeuristics.hasPaymentSignal("합계 10,700"))
    }

    @Test func paymentSignalDetectedFromWonSuffix() {
        #expect(CandidateHeuristics.hasPaymentSignal("3300원 결제"))
    }

    @Test func paymentSignalDetectedFromWonSymbol() {
        #expect(CandidateHeuristics.hasPaymentSignal("₩12,000"))
    }

    @Test func paymentSignalDetectedFromKRWPrefix() {
        #expect(CandidateHeuristics.hasPaymentSignal("KRW 25020"))
    }

    @Test func paymentSignalDetectedFromKeywordOnly() {
        // Push notification with keyword but missing amount
        #expect(CandidateHeuristics.hasPaymentSignal("결제 승인 일시불"))
    }

    @Test func noPaymentSignalInLandscapeOCRText() {
        // Scenery photo with no payment signals
        #expect(!CandidateHeuristics.hasPaymentSignal("바다와 노을 풍경 사진"))
        #expect(!CandidateHeuristics.hasPaymentSignal("Welcome to the conference"))
        #expect(!CandidateHeuristics.hasPaymentSignal(""))
        #expect(!CandidateHeuristics.hasPaymentSignal("   \n  \t "))
    }

    @Test func loneDigitsWithoutCurrencyAreNotPaymentSignal() {
        // Timestamp metadata is not considered payment signal
        #expect(!CandidateHeuristics.hasPaymentSignal("2026 05 18 12:34"))
    }

    // MARK: - names on a payment's own line

    @Test func trailingNameAfterTime() {
        #expect(CandidateHeuristics.trailingName("10/10 12:41 찌개애감동") == "찌개애감동")
    }

    @Test func trailingNameCutsRunningTotal() {
        #expect(CandidateHeuristics.trailingName("21:05 쿠팡이츠 누적1,034,700원") == "쿠팡이츠")
    }

    @Test func trailingNameIsNilWhenNothingFollows() {
        #expect(CandidateHeuristics.trailingName("롯데카드 승인 박*우님 57,800원 일시불 10/08") == nil)
    }

    @Test func easyPayNames() {
        #expect(CandidateHeuristics.easyPayName("12,000원 · 씨네Q 신도림") == "씨네Q 신도림")
        #expect(CandidateHeuristics.easyPayName("GS25 선릉역점에서 4,600원을 결제했어요.") == "GS25 선릉역점")
    }

    @Test func anchoredMerchantFollowsEachAmount() {
        let lines = [
            "토스", "토스페이 결제 완료", "GS25 선릉역점에서 4,600원을 결제했어요.", "우리카드",
            "우리카드(9*0*)승인 정*아님 15,000원 일시불", "10/11 08:47 카카오T 택시 누적389,200원",
        ]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 4600, lines: lines) == "GS25 선릉역점")
        #expect(CandidateHeuristics.anchoredMerchant(amount: 15000, lines: lines) == "카카오T 택시")
        #expect(CandidateHeuristics.anchoredMerchant(amount: 0, lines: lines) == nil)
    }

    @Test func anchoredMerchantMatchesAmountWithoutSeparator() {
        let lines = ["15000원 일시불", "10/11 08:47 카카오T 택시"]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 15000, lines: lines) == "카카오T 택시")
    }

    @Test func anchoredMerchantTakesTheLineBelowABareDate() {
        let lotte = ["롯데 오*림님 52,000원 일시불", "10/01 21:05", "CGV 용산아이파크몰"]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 52000, lines: lotte) == "CGV 용산아이파크몰")
        let hyundai = ["김민준 님, 현대 Z work 승인", "8,640원 일시불, 12/2 20:27", "네이버페이", "누적867,767원"]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 8640, lines: hyundai) == "네이버페이")
    }

    @Test func anchoredMerchantPrefersTheLineBetweenAmountAndDate() {
        let lines = ["강*민님 7,800원 일시불 승인", "서브웨이 판교점", "10.08 (목) 12:35 • 누적 845,000원", "1분 전"]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 7800, lines: lines) == "서브웨이 판교점")
    }

    @Test func anchoredMerchantIgnoresDateNeighborsOutsideCardApprovals() {
        let list = ["스타벅스 강남점", "4,800원", "11/24 08:10", "이마트 성수점", "52,000원"]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 4800, lines: list) == nil)
        let receipt = ["스타벅스 강남R점", "합계 9,000원", "거래일시 2026.11.24 12:30", "카드번호 5678-****-****-1234"]
        #expect(CandidateHeuristics.anchoredMerchant(amount: 9000, lines: receipt) == nil)
    }

    @Test func anchoredMerchantSkipsClocksBelowABareDate() {
        for below in ["오전 11:52", "1분 전", "지금"] {
            let lines = ["27,500원 일시불", "10/10 18:22", below]
            #expect(CandidateHeuristics.anchoredMerchant(amount: 27500, lines: lines) == nil, "\(below)")
        }
    }

    @Test func merchantsPutNamesAfterTimesFirstAndSkipClocks() {
        let ocr = "9:41\n10월 10일 금요일\n카카오톡\n엄마\n삼성카드 승인 김O규\n27,500원 일시불\n10/10 18:22 아웃백 강남점\n오전 11:52"
        let candidates = CandidateHeuristics.merchants(from: ocr)
        #expect(candidates.first == "아웃백 강남점")
        #expect(!candidates.contains("9:41"))
        #expect(!candidates.contains("금요일"))
        #expect(!candidates.contains { $0.contains("11:52") })
    }

    @Test func secondsMeridiemAndDigitsAreNotNames() {
        #expect(CandidateHeuristics.trailingName("2026-10-09 18:32:11") == nil)
        #expect(CandidateHeuristics.trailingName("10/09 14:22:35 스타벅스") == "스타벅스")
        #expect(CandidateHeuristics.trailingName("11:52 AM") == nil)
        #expect(CandidateHeuristics.trailingName("2026-10-09 18:32 #0012") == nil)
    }

    @Test func receiptTimestampWithSecondsDoesNotLeadCandidates() {
        let ocr = "이마트 성수점\n2026-10-09 18:32:11\n서울우유 1L\n합계 43,970"
        #expect(CandidateHeuristics.merchants(from: ocr).first == "이마트 성수점")
    }

    @Test func linesWithoutLettersAreNotCandidates() {
        #expect(!CandidateHeuristics.merchants(from: "16°\n스타벅스 강남점").contains("16°"))
    }

    @Test func weekdayAfterDateIsNotPartOfTheName() {
        #expect(CandidateHeuristics.trailingName("10/09(금) 스타벅스 강남점 12,000원") == "스타벅스 강남점")
        let ocr = "10/09(금) 스타벅스 강남점 12,000원\n10/08(목) GS25 선릉역점 4,600원"
        #expect(CandidateHeuristics.merchants(from: ocr) == ["스타벅스 강남점", "GS25 선릉역점"])
    }

    @Test func bracketsInNamesStayWholeAndLabelsAreNotNames() {
        #expect(CandidateHeuristics.trailingName("10/10 12:41 (주)이마트") == "(주)이마트")
        #expect(CandidateHeuristics.trailingName("10/10 12:41 스타벅스(강남점)") == "스타벅스(강남점)")
        #expect(CandidateHeuristics.trailingName("10/10 12:41 \"GS25\"") == "GS25")
        #expect(CandidateHeuristics.trailingName("10/10 12:41 [Web발신]") == nil)
    }

    @Test func enrichAnchorsEachTransaction() {
        let extraction = PaymentExtraction(transactions: [
            PaymentTransaction(date: "2026-10-11", amount: 4600, merchant: "", category: "", items: []),
            PaymentTransaction(date: "2026-10-11", amount: 15000, merchant: "", category: "", items: []),
        ])
        let ocr = "GS25 선릉역점에서 4,600원을 결제했어요.\n우리카드(9*0*)승인 15,000원 일시불\n10/11 08:47 카카오T 택시 누적389,200원"
        let enriched = CandidateHeuristics.enrich(extraction, ocrText: ocr)
        #expect(enriched[0].merchantCandidates.first == "GS25 선릉역점")
        #expect(enriched[1].merchantCandidates.first == "카카오T 택시")
    }
}
