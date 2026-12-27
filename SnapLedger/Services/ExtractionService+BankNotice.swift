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

    /// One transaction for spending, none for any other kind.
    func extraction(date: String) -> PaymentExtraction {
        guard kind == .spending else { return PaymentExtraction(transactions: []) }
        return PaymentExtraction(transactions: [
            PaymentTransaction(
                date: date, amount: amount,
                merchant: payee.trimmingCharacters(in: .whitespacesAndNewlines), category: category, items: []
            ),
        ])
    }
}

extension FoundationModelsExtractionService {
    static func bankNoticeInstructions(customGuide: String, categories: [String]) -> String {
        let labels = categories.map(sanitizeCategoryLabel).filter { !$0.isEmpty }
        let categoryRule = labels.isEmpty
            ? "항상 빈 문자열." : "다음 중 하나: \(labels.joined(separator: ", ")). 모르면 빈 문자열."
        let base = """
        은행 입출금 알림 한 건에서 정보를 뽑으세요. 입력에 있는 글자만 쓰세요.
        - payee: 돈을 받은 상대방 이름이나 요금 이름을 입력에 적힌 그대로. '→' 뒤나 따로 떨어진 줄에 있는 경우가 많음. \
        은행 이름, 보낸 사람의 통장 이름, 계좌번호, '출금'·'자동이체'·'FBS출금'·'잔액'은 payee가 아님. 상대방이 따로 없으면 '대출이자' 같은 항목 이름을 쓰기.
        - amount: 빠져나간 금액. '잔액' 숫자는 절대 사용 금지.
        - kind: 물건값·요금·보험료·이자·월세·송금처럼 돈을 쓴 것은 지출. 다른 사람 이름으로 보낸 돈도 지출. 들어온 돈은 입금. 카드사로 나간 카드값은 카드대금. 적금·예금·투자·내 다른 통장으로 옮긴 것은 저축·내계좌. 아직 안 나갔거나 실패한 것은 예정·실패.
        - category: \(categoryRule)
        """
        return appendingCustomGuide(customGuide, to: base)
    }

    /// The payee, or empty when the notice does not print it: the model can answer the prompt's own example.
    static func printedPayee(_ payee: String, in text: String) -> String {
        ExtractionRules.isMadeUpItemName(payee, sourceText: text) ? "" : payee
    }

    /// Bank notices get their own prompt; other text goes the same way as text read off a screen.
    func extractSharedText(_ text: String) async throws -> PaymentExtraction {
        guard BankNoticeRules.isBankNotice(text) else { return try await extract(from: text) }
        if BankNoticeRules.holdsNoSpending(text) { return PaymentExtraction(transactions: []) }
        let instructions = Self.bankNoticeInstructions(customGuide: customGuide, categories: categories)
        // The model reads a savings account the money left from as savings, or as the payee.
        let source = BankNoticeRules.withoutSourceAccount(BankNoticeRules.withoutNextDueDate(text))
        var notice = try await LanguageModelSession(instructions: instructions)
            .respond(to: source, generating: BankNotice.self).content
        // The model sometimes answers a fee or a balance.
        notice.amount = BankNoticeRules.movedAmount(in: text) ?? notice.amount
        notice.payee = Self.printedPayee(notice.payee, in: text)
        return notice.extraction(date: BankNoticeRules.date(in: text, today: .now))
    }
}
