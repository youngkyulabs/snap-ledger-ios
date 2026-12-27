import Foundation

/// Text rules for bank deposit and withdrawal notices (pure).
enum BankNoticeRules {
    /// A notice is short; longer text is an article, a chat or several messages.
    static let maxNoticeLength = 300

    private static func contains(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// The text without account names ("입출금통장"), which name no movement, and without the next debit.
    private static func body(of text: String) -> String {
        withoutNextDueDate(text).replacingOccurrences(of: "입출금", with: "")
    }

    /// Whether the text is one notice of money entering or leaving a bank account, not a card approval or an order.
    static func isBankNotice(_ text: String) -> Bool {
        guard text.count <= maxNoticeLength else { return false }
        let body = body(of: text)
        // Everyday verbs count only right after an amount ("50,000원을 보냈어요").
        return contains(#"출금|입금|이체|원(?:을|이)?\s*(?:보냈|받았|빠져나|옮겼)"#, in: body)
            && !contains(#"일시불|할부|개월|승인|주문|무통장|가상계좌|입금(?:이|을)?\s*확인"#, in: body)
            && !holdsSeveralAmounts(body)
    }

    private static func withoutBalancesAndFees(_ body: String) -> String {
        body.replacingOccurrences(
            of: #"(?:잔액|수수료)\s*:?\s*[\d,]+\s*원?"#, with: "", options: .regularExpression
        )
    }

    /// Distinct amounts other than balances and fees.
    private static func movedAmounts(in body: String) -> [Int] {
        CandidateHeuristics.amounts(from: withoutBalancesAndFees(body))
    }

    /// Whether the text may be several notices: different amounts, or one amount on more than one line.
    private static func holdsSeveralAmounts(_ body: String) -> Bool {
        let amounts = movedAmounts(in: body)
        guard let amount = amounts.first else { return false }
        let lines = withoutBalancesAndFees(body).components(separatedBy: .newlines)
        return amounts.count > 1 || PaymentText.amountLineIndices(amount: amount, lines: lines).count > 1
    }

    /// The one amount that moved, or nil when the notice prints none or several.
    static func movedAmount(in text: String) -> Int? {
        let amounts = movedAmounts(in: body(of: text))
        return amounts.count == 1 ? amounts.first : nil
    }

    /// Whether the wording alone shows that no new spending took place.
    static func holdsNoSpending(_ text: String) -> Bool {
        let body = body(of: text)
        let notMoved = #"(?:출금|이체|납부|결제|빠져나갈)[이가될할되\s]{0,5}예정(?!\s*일)|잔액\S*\s*부족|실패"#
            + #"|(?:출금|이체)(?:이|가|을|를)?\s*취소|(?:출금|이체|처리)\S*지 (?:않|못)"#
        if contains(notMoved, in: body) { return true }
        if contains("입금|받았", in: body), !contains("출금|보냈|이체|빠져나|옮겼", in: body) { return true }
        if contains("카드대금|결제대금", in: body) { return true }
        let ownMoney = #"(?<!누)적금|청약|비상금(?!대출)|저금통|세이프박스|본인계좌|내계좌(?!에서|\()|내 계좌로|→\s*내 (?:계좌|통장)"#
        if contains(ownMoney, in: withoutSourceAccount(body)) { return true }
        // A card issuer as the payee, alone or as "BC카드결제", is that card's bill; the first line can be the title.
        return body.components(separatedBy: .newlines)
            .flatMap { $0.components(separatedBy: "→") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .dropFirst()
            .contains { ($0.hasSuffix("카드") || $0.hasSuffix("카드결제")) && PaymentText.isCardIssuerName($0) }
    }

    /// The text without the savings account the money leaves from: before an arrow, or "비상금통장에서", "비상금통장(1234)".
    static func withoutSourceAccount(_ text: String) -> String {
        let savings = "(?:적금|청약|비상금|저금통|세이프박스|내계좌)"
        return text.replacingOccurrences(of: "[^\\n→]*" + savings + "[^\\n→]*→", with: "→", options: .regularExpression)
            .replacingOccurrences(
                of: "(?m)^([^\\n→]*?)" + savings + #"[^\n|\d]{0,6}(?:에서|\(\d+\))"#,
                with: "$1", options: .regularExpression
            )
    }

    private static let dueDate = #"예정[ \t]*일[ \t]*:?[ \t]*\d[\d./월일\- ]*"#

    /// The text without "다음 출금 예정일 1/24" or "다음 달 출금 예정 금액 52,000원", which the model reads as a debit
    /// that has not happened yet. Kept when no amount is left, since the notice is then about that debit.
    static func withoutNextDueDate(_ text: String) -> String {
        let next = #"다음[^\n]*?예정(?:[ \t]*일)?(?:[ \t]*금액)?[ \t]*:?[ \t]*(?:\d[\d./,월일원\- ]*)?"#
        let cleared = text.replacingOccurrences(of: next, with: "", options: .regularExpression)
        return movedAmounts(in: cleared).isEmpty ? text : cleared
    }

    /// The notice's only date as "yyyy-MM-dd", or empty when it prints none or several. Due and arrival dates do not count.
    static func date(in text: String, today: Date, calendar: Calendar = .current) -> String {
        let full = #"(?<!\d)((?:19|20)\d{2})(?:[-./]|년\s*)(\d{1,2})(?:[-./]|월\s*)(\d{1,2})(?!\d)"#
        // "4.5%", "3.5만" and "3/12회차" are not dates.
        let bare = #"(?<![\d.])(\d{1,2})[/.](\d{1,2})(?!\d|,\d{3}|\s*[%만회])"#
        let korean = #"(\d{1,2})월\s*(\d{1,2})일"#
        guard let regex = try? NSRegularExpression(pattern: [full, bare, korean].joined(separator: "|")) else { return "" }
        let arrival = #"(?:\d{1,2}[/.]\d{1,2}|\d{1,2}월\s*\d{1,2}일)[^\n\d]{0,10}예정"#
        let printed = withoutNextDueDate(text)
            .replacingOccurrences(of: dueDate + "|" + arrival, with: "", options: .regularExpression)
        let ns = printed as NSString
        let year = calendar.component(.year, from: today)
        let matches = regex.matches(in: printed, range: NSRange(location: 0, length: ns.length))
        let dates = Set(matches.compactMap { match -> String? in
            func group(_ index: Int) -> Int? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : Int(ns.substring(with: range))
            }
            // Only one alternative matches, so the other groups are empty.
            guard let month = group(2) ?? group(4) ?? group(6), let day = group(3) ?? group(5) ?? group(7),
                  (1...12).contains(month), (1...31).contains(day)
            else { return nil }
            let date = "\((group(1) ?? year).zeroPadded(4))-\(month.zeroPadded(2))-\(day.zeroPadded(2))"
            return group(1) == nil ? ExtractionRules.snapYearToNearest(date, today: today, calendar: calendar) : date
        })
        return dates.count == 1 ? dates.first ?? "" : ""
    }
}
