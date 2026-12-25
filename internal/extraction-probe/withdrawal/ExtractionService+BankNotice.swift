import Foundation
import FoundationModels

/// What a bank notice reports, as the model reads it.
@Generable
enum BankNoticeKind: String, Equatable, Sendable {
    case spending = "지출"
    case deposit = "입금"
    case cardBill = "카드대금"
    case ownMoney = "저축·내계좌"
    case notMoved = "예정·실패"
}

@Generable
struct BankNotice: Equatable, Sendable {
    @Guide(description: "돈을 받은 상대방 이름이나 요금 이름. 은행 이름, 내 통장 이름, '출금'·'자동이체' 같은 거래 종류는 아님. 없으면 빈 문자열.")
    var payee: String

    @Guide(description: "빠져나간 금액(원), 정수. 잔액은 아님.")
    var amount: Int

    @Guide(description: "알림의 종류")
    var kind: BankNoticeKind

    @Guide(description: "instructions의 카테고리 목록 중 하나. 모르면 빈 문자열.")
    var category: String
}

/// Text rules for bank deposit and withdrawal notices (pure).
enum BankNoticeRules {
    private static let movementWords = ["출금", "입금", "이체", "보냈", "받았", "빠져나", "옮겼"]
    private static let cardWords = ["일시불", "할부", "개월", "승인"]
    private static let notMovedWords = ["예정", "부족", "실패", "않았", "못했"]
    private static let incomingWords = ["입금", "받았"]
    private static let outgoingWords = ["출금", "보냈", "이체", "빠져나", "옮겼"]
    private static let cardBillWords = ["카드대금", "결제대금", "카드결제"]
    private static let ownMoneyWords = ["적금", "청약", "비상금", "저금통", "세이프박스", "본인계좌", "내 계좌", "내계좌"]

    /// Account names such as "입출금통장" name no movement.
    private static func movementText(_ text: String) -> String {
        text.replacingOccurrences(of: "입출금", with: "")
    }

    static func isBankNotice(_ text: String) -> Bool {
        let body = movementText(text)
        return movementWords.contains(where: body.contains) && !cardWords.contains(where: body.contains)
    }

    /// Whether the wording alone shows that no new spending took place.
    static func holdsNoSpending(_ text: String) -> Bool {
        let body = movementText(text)
        if notMovedWords.contains(where: body.contains) { return true }
        if incomingWords.contains(where: body.contains), !outgoingWords.contains(where: body.contains) { return true }
        if (cardBillWords + ownMoneyWords).contains(where: body.contains) { return true }
        // A payee that is a card issuer means the card's bill.
        return body.components(separatedBy: .newlines)
            .flatMap { $0.components(separatedBy: "→") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .dropFirst()
            .contains { $0.hasSuffix("카드") && PaymentText.isCardIssuerName($0) }
    }

    /// The notice's only date as "yyyy-MM-dd", or empty.
    static func date(in text: String, today: Date, calendar: Calendar = .current) -> String {
        let pattern = #"(?<!\d)(?:((?:19|20)\d{2})[-./])?(\d{1,2})[/.](\d{1,2})(?!\d|,\d{3})|(\d{1,2})월\s*(\d{1,2})일"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let ns = text as NSString
        let year = calendar.component(.year, from: today)
        let dates = Set(regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match -> String? in
            func group(_ index: Int) -> Int? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : Int(ns.substring(with: range))
            }
            guard let month = group(2) ?? group(4), let day = group(3) ?? group(5),
                  (1...12).contains(month), (1...31).contains(day) else { return nil }
            let raw = "\((group(1) ?? year).zeroPadded(4))-\(month.zeroPadded(2))-\(day.zeroPadded(2))"
            return group(1) == nil ? ExtractionRules.snapYearToNearest(raw, today: today, calendar: calendar) : raw
        })
        return dates.count == 1 ? dates.first ?? "" : ""
    }
}

extension FoundationModelsExtractionService {
    static func bankNoticeInstructions(categories: [String]) -> String {
        """
        은행 입출금 알림 한 건에서 정보를 뽑으세요. 입력에 있는 글자만 쓰세요.
        - payee: 돈을 받은 상대방 이름이나 요금 이름을 입력에 적힌 그대로. '→' 뒤나 따로 떨어진 줄에 있는 경우가 많음. 은행 이름, 보낸 사람의 통장 이름, 계좌번호, '출금'·'자동이체'·'FBS출금'·'잔액'은 payee가 아님. 상대방이 따로 없으면 '대출이자' 같은 항목 이름을 쓰기.
        - amount: 빠져나간 금액. '잔액' 숫자는 절대 사용 금지.
        - kind: 물건값·요금·보험료·이자·월세·송금처럼 돈을 쓴 것은 지출. 다른 사람 이름으로 보낸 돈도 지출. 들어온 돈은 입금. 카드사로 나간 카드값은 카드대금. 적금·예금·투자·내 다른 통장으로 옮긴 것은 저축·내계좌. 아직 안 나갔거나 실패한 것은 예정·실패.
        - category: 다음 중 하나: \(categories.map(sanitizeCategoryLabel).joined(separator: ", ")). 모르면 빈 문자열.
        """
    }

    func extractBankNotice(from text: String, today: Date) async throws -> PaymentExtraction {
        if BankNoticeRules.holdsNoSpending(text) { return PaymentExtraction(transactions: []) }
        let notice = try await LanguageModelSession(instructions: Self.bankNoticeInstructions(categories: categories))
            .respond(to: text, generating: BankNotice.self).content
        guard notice.kind == .spending else { return PaymentExtraction(transactions: []) }
        return PaymentExtraction(transactions: [
            PaymentTransaction(
                date: BankNoticeRules.date(in: text, today: today), amount: notice.amount,
                merchant: notice.payee, category: notice.category, items: []
            ),
        ])
    }
}
