import Foundation

extension FoundationModelsExtractionService {
    /// Known card issuer prefixes for filtering merchant field.
    static let cardIssuerPrefixes: [String] = [
        "현대카드", "신한카드", "삼성카드", "BC카드", "비씨카드",
        "롯데카드", "국민카드", "KB카드", "KB국민카드",
        "하나카드", "농협카드", "NH농협카드", "우리카드",
        "씨티카드", "광주카드", "전북카드", "수협카드",
    ]

    /// Short issuer and card-app titles a notification shows above the payment. Matched exactly, since a prefix
    /// match would also catch merchants such as "삼성서울병원".
    static let cardIssuerShortNames: Set<String> = [
        "신한", "삼성", "현대", "롯데", "LOTTE", "KB", "국민", "KB국민", "하나", "우리", "농협", "NH", "BC", "씨티",
        "신한 SOL페이", "신한SOL페이", "SOL페이", "KB PAY", "KB페이",
    ]

    /// Whether a merchant answer is the cardholder or the card product on a notification's greeting line, such as
    /// "김민준" or "현대 Z work" in "김민준 님, 현대 Z work 승인". Spacing and the "*" of masked names are ignored;
    /// a name followed by "님에게" or "님이", or in text without a card approval, is a transfer's other party.
    static func isCardholderGreeting(_ merchant: String, sourceText: String?) -> Bool {
        guard let sourceText, cardApprovalWords.contains(where: sourceText.contains) else { return false }
        var letters = merchant.filter { !$0.isWhitespace && $0 != "*" }
        if letters.hasSuffix("님") { letters.removeLast() }
        guard !letters.isEmpty else { return false }
        let name = letters.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s*]*"#)
        let pattern = #"\#(name)[\s*]*님(?![가-힣])|님[\s,]*\#(name)\s*승인"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        return regex.firstMatch(in: sourceText, range: NSRange(location: 0, length: (sourceText as NSString).length)) != nil
    }

    /// Words that mark a card approval notification.
    static let cardApprovalWords = ["승인", "일시불", "할부"]

    static func isCardIssuerName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return cardIssuerPrefixes.contains { trimmed.hasPrefix($0) }
            || cardIssuerShortNames.contains(trimmed.uppercased())
    }
}
