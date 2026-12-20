import Foundation

extension FoundationModelsExtractionService {
    /// A date written as 2026-11-24, 11월 24일, or a bare 11/24 or 11.24 followed by a time or weekday (or an 11/24
    /// ending its line), so ratings, weights, percentages and addresses are not read as dates. The year group is
    /// set only for the first form.
    private static let sourceDatePattern: NSRegularExpression? = {
        let full = #"((?:19|20)\d{2})[-./](\d{1,2})[-./](\d{1,2})(?![\d,])"#
        let timeOrWeekday = #"(?=\s*(?:\d{1,2}:\d{2}|\(?[월화수목금토일]\)|[월화수목금토일]요일))"#
        let slashAtLineEnd = #"(?<=/\d|/\d\d)(?=[ \t]*$)"#
        let bare = #"(\d{1,2})[/.](\d{1,2})(?:"# + timeOrWeekday + "|" + slashAtLineEnd + ")"
        let korean = #"(\d{1,2})\s*월\s*(\d{1,2})\s*일"#
        return try? NSRegularExpression(pattern: #"(?m)(?<!\d)(?:"# + [full, bare, korean].joined(separator: "|") + ")")
    }()

    /// Dates written in the text as "yyyy-MM-dd", using `year` where the text gives none.
    static func sourceDates(in text: String, year: Int) -> [String] {
        guard let regex = sourceDatePattern else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            func group(_ index: Int) -> Int? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : Int(ns.substring(with: range))
            }
            // Only one alternative matches, so the other groups are empty.
            guard let month = group(2) ?? group(4) ?? group(6),
                  let day = group(3) ?? group(5) ?? group(7),
                  (1...12).contains(month), (1...31).contains(day)
            else { return nil }
            return "\((group(1) ?? year).zeroPadded(4))-\(month.zeroPadded(2))-\(day.zeroPadded(2))"
        }
    }

    /// The transaction's date before the year step: the model's, or the one printed beside its amount when the model
    /// left it empty or gave one the text never prints (it can answer the prompt's today).
    static func resolvedDate(
        _ t: PaymentTransaction, sourceText: String, transactionCount: Int,
        today: Date, calendar: Calendar
    ) -> String {
        let year = calendar.component(.year, from: today)
        // With several payments, a line below one amount may hold the next payment's date.
        let linesBelow = transactionCount == 1 ? 2 : 0
        if t.date.trimmingCharacters(in: .whitespaces).isEmpty {
            return sourceDate(amount: t.amount, sourceText: sourceText, year: year, linesBelow: linesBelow) ?? ""
        }
        guard !monthDayIsWritten(t.date, in: sourceText),
              let written = sourceDate(
                  amount: t.amount, sourceText: sourceText, year: year, linesBelow: linesBelow, anchoredOnly: true
              )
        else { return t.date }
        let stepped = !hasExplicitYear(sourceText)
            ? snapYearToNearest(written, today: today, calendar: calendar)
            : normalizeYear(written, today: today, calendar: calendar)
        // A payment is not in the future, so a later date beside the amount is a screening, arrival or due date.
        return isRecentPast(stepped, today: today, calendar: calendar) ? written : t.date
    }

    /// Whether `date` falls on `today` or within the 90 days before it.
    private static func isRecentPast(_ date: String, today: Date, calendar: Calendar) -> Bool {
        guard let parts = dateParts(date),
              let day = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)),
              let days = calendar.dateComponents(
                  [.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: today)
              ).day
        else { return false }
        return (0...90).contains(days)
    }

    /// Whether a line holds a won amount other than a running total, balance, limit or reward.
    private static func holdsPaymentAmount(_ line: String) -> Bool {
        let bookkeeping = #"(?:누적|잔액|한도|포인트|적립|캐시백)\s*:?\s*[\d,]+\s*원"#
        let cleared = line.replacingOccurrences(of: bookkeeping, with: "", options: .regularExpression)
        return cleared.range(of: #"\d[\d,]*\s*원"#, options: .regularExpression) != nil
    }

    /// The date written next to a payment's amount (its line, or also `linesBelow` lines under it), or else the text's
    /// only date unless `anchoredOnly`, which also stops below the amount at another payment's amount. Nil when the
    /// amount's lines disagree.
    static func sourceDate(
        amount: Int, sourceText: String, year: Int, linesBelow: Int, anchoredOnly: Bool = false
    ) -> String? {
        let lines = sourceText.components(separatedBy: .newlines)
        let anchored = CandidateHeuristics.amountLineIndices(amount: amount, lines: lines).compactMap { index in
            var window = lines[index..<min(index + 1 + linesBelow, lines.count)]
            // Below the amount, a line with another payment's amount belongs to that payment.
            if anchoredOnly, let next = window.dropFirst().firstIndex(where: holdsPaymentAmount) {
                window = window[..<next]
            }
            return window.lazy.compactMap { sourceDates(in: $0, year: year).first }.first
        }
        if anchored.isEmpty && anchoredOnly { return nil }
        let dates = Set(anchored.isEmpty ? sourceDates(in: sourceText, year: year) : anchored)
        return dates.count == 1 ? dates.first : nil
    }

    /// Whether the text prints the month and day of `date` in any form (M/D, M.D, M-D, M월 D일), with or without a
    /// time or weekday after it.
    static func monthDayIsWritten(_ date: String, in text: String) -> Bool {
        guard let parts = dateParts(date) else { return false }
        let pattern = #"(?<!\d)0?"# + "\(parts.month)" + #"(?:\s*[-./]\s*|\s*월\s*)0?"# + "\(parts.day)" + #"(?!\d)"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}
