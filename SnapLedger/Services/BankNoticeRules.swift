import Foundation

/// Text rules for bank deposit and withdrawal notices (pure).
enum BankNoticeRules {
    /// A notice is short; longer text is an article, a chat or several messages.
    static let maxNoticeLength = 300

    private static func contains(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Account names ("입출금통장") name no movement, and a check card ("체크카드결제") has no card bill.
    private static func body(of text: String) -> String {
        text.replacingOccurrences(of: "입출금", with: "").replacingOccurrences(of: "체크카드", with: "")
    }

    /// Whether the text is one notice of money entering or leaving a bank account, not a card approval or an order.
    static func isBankNotice(_ text: String) -> Bool {
        guard text.count <= maxNoticeLength else { return false }
        let body = body(of: text)
        // Everyday verbs count only right after an amount ("50,000원을 보냈어요").
        return contains(#"출금|입금|이체|원(?:을|이)?\s*(?:보냈|받았|빠져나|옮겼)"#, in: body)
            && !contains("일시불|할부|개월|승인|주문|무통장|가상계좌", in: body)
            && movedAmounts(in: body).count <= 1
    }

    /// Distinct amounts other than balances and fees.
    private static func movedAmounts(in body: String) -> Set<Int> {
        let cleared = body.replacingOccurrences(
            of: #"(?:잔액|수수료)\s*:?\s*[\d,]+\s*원?"#, with: "", options: .regularExpression
        )
        return Set(CandidateHeuristics.amounts(from: cleared))
    }

    /// The one amount that moved, or nil when the notice prints none or several.
    static func movedAmount(in text: String) -> Int? {
        let amounts = movedAmounts(in: body(of: text))
        return amounts.count == 1 ? amounts.first : nil
    }

    /// Whether the wording alone shows that no new spending took place.
    static func holdsNoSpending(_ text: String) -> Bool {
        let body = body(of: text)
        let notMoved = #"예정(?!\s*일)|부족|실패|(?:출금|이체)\s*취소|(?:출금|이체|처리)\S*지 (?:않|못)"#
        if contains(notMoved, in: body) { return true }
        if contains("입금|받았", in: body), !contains("출금|보냈|이체|빠져나|옮겼", in: body) { return true }
        if contains("카드대금|결제대금|카드결제", in: body) { return true }
        // An account of one's own counts where the money goes, not where it leaves from.
        let ownMoney = #"적금|청약|비상금(?!대출)|저금통|세이프박스|본인계좌|내계좌(?!에서|\()|내 계좌로|→\s*내 계좌"#
        if contains(ownMoney, in: body) { return true }
        // A card issuer as the payee is that card's bill; the first line can be the notice's title.
        return body.components(separatedBy: .newlines)
            .flatMap { $0.components(separatedBy: "→") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .dropFirst()
            .contains { $0.hasSuffix("카드") && PaymentText.isCardIssuerName($0) }
    }

    private static let dueDate = #"예정[ \t]*일[ \t]*:?[ \t]*\d[\d./월일\- ]*"#

    /// The text without "다음 출금 예정일 1/24", which the model reads as a debit that has not happened yet.
    static func withoutNextDueDate(_ text: String) -> String {
        text.replacingOccurrences(of: #"다음[^\n\d]*"# + dueDate, with: "", options: .regularExpression)
    }

    /// The notice's only date as "yyyy-MM-dd", or empty when it prints none or several. A next due date does not count.
    static func date(in text: String, today: Date, calendar: Calendar = .current) -> String {
        let pattern = #"(?<![\d.])(?:((?:19|20)\d{2})[-./])?(\d{1,2})[/.](\d{1,2})(?!\d|,\d{3}|\s*[%만])|(\d{1,2})월\s*(\d{1,2})일"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let printed = text.replacingOccurrences(of: dueDate, with: "", options: .regularExpression)
        let ns = printed as NSString
        let year = calendar.component(.year, from: today)
        let matches = regex.matches(in: printed, range: NSRange(location: 0, length: ns.length))
        let dates = Set(matches.compactMap { match -> String? in
            func group(_ index: Int) -> Int? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : Int(ns.substring(with: range))
            }
            guard let month = group(2) ?? group(4), let day = group(3) ?? group(5),
                  (1...12).contains(month), (1...31).contains(day)
            else { return nil }
            let date = "\((group(1) ?? year).zeroPadded(4))-\(month.zeroPadded(2))-\(day.zeroPadded(2))"
            return group(1) == nil ? ExtractionRules.snapYearToNearest(date, today: today, calendar: calendar) : date
        })
        return dates.count == 1 ? dates.first ?? "" : ""
    }
}
