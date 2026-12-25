import Foundation

/// Corrects the model's answer against the source text: dates and years, issuer names, item breakdowns, duplicate rows.
enum ExtractionRules {
    /// Placeholder prefixes used in prompt examples to detect hallucination.
    static let exampleMerchantPrefix = "예시상호"
    static let exampleItemPrefix = "예시품목"

    static func looksLikeExampleLeak(_ trans: PaymentTransaction) -> Bool {
        trans.merchant.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(exampleMerchantPrefix)
    }

    /// Payment provider aliases normalized to standard names. Keys must be upper-cased — lookup uses `uppercased()`.
    static let paymentProviderNormalization: [String: String] = [
        "NAVER FINANCIAL": "네이버페이",
        "NAVER PAY": "네이버페이",
        "NAVERPAY": "네이버페이",
        "네이버파이낸셜": "네이버페이",
        "KAKAOPAY": "카카오페이",
        "KAKAO PAY": "카카오페이",
        "카카오페이먼츠": "카카오페이",
        "토스페이먼츠": "토스페이",
        "TOSSPAYMENTS": "토스페이",
        "TOSS PAYMENTS": "토스페이",
    ]

    /// Regex for detecting presence of date tokens in OCR text.
    private static let datePresence: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\d{4}[-./]\d{1,2}[-./]\d{1,2}|\b(0?[1-9]|1[0-2])[-./](0?[1-9]|[12]\d|3[01])\b|\d{1,2}\s*월\s*\d{1,2}\s*일"#
    )

    static func hasDateToken(_ text: String) -> Bool {
        // Conservative fallback on regex compilation failure
        guard let re = datePresence else { return true }
        let range = NSRange(text.startIndex..., in: text)
        return re.firstMatch(in: text, range: range) != nil
    }

    /// Regex for a year stated by the source text. Requires a 19xx/20xx run that is not part of a
    /// longer digit group and, for the separated form, a valid month and day — otherwise account
    /// numbers such as `123456-78-901234` read as a date.
    private static let explicitYearPresence: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<!\d)(19|20)\d{2}(?:[-./](?:0?[1-9]|1[0-2])[-./](?:0?[1-9]|[12]\d|3[01])(?!\d)|\s*년)"#
    )

    /// Whether the source text states a year. When it does not, a model-supplied year carries no
    /// information and only the month/day may be trusted.
    static func hasExplicitYear(_ text: String) -> Bool {
        // Conservative fallback on regex compilation failure
        guard let re = explicitYearPresence else { return true }
        let range = NSRange(text.startIndex..., in: text)
        return re.firstMatch(in: text, range: range) != nil
    }

    /// Year/month/day split out of a raw date string.
    struct DateParts {
        let year: Int
        let month: Int
        let day: Int
    }

    /// Splits a date string into components, accepting `-`, `/`, and `.` separators.
    static func dateParts(_ raw: String) -> DateParts? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")
            .split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day)
        else { return nil }
        return DateParts(year: year, month: month, day: day)
    }

    /// Noon of the extracted day in the user's calendar, so the entry stays on that day in any time zone.
    static func parseDate(_ raw: String, calendar: Calendar = .current) -> Date? {
        guard let parts = dateParts(raw) else { return nil }
        let components = DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    /// Rebuilds a date from its month/day by choosing the year that places it nearest to today.
    /// Used when the source text states no year: the model's year is discarded rather than nudged
    /// by a single step, which previously left dates two or more years off uncorrected. The same
    /// 2-day future slack as `normalizeYear` absorbs timezone skew. Input that cannot be parsed, or
    /// whose month/day does not exist in the snapped year, is returned unchanged.
    static func snapYearToNearest(
        _ raw: String,
        today: Date,
        calendar: Calendar = .current
    ) -> String {
        guard let parts = dateParts(raw) else { return raw }

        let todayYear = calendar.component(.year, from: today)
        var comps = DateComponents()
        comps.year = todayYear
        comps.month = parts.month
        comps.day = parts.day
        guard let candidate = calendar.date(from: comps),
              calendar.component(.month, from: candidate) == parts.month,
              calendar.component(.day, from: candidate) == parts.day
        else { return raw }

        let todayStart = calendar.startOfDay(for: today)
        let days = calendar.dateComponents(
            [.day], from: todayStart, to: calendar.startOfDay(for: candidate)
        ).day ?? 0

        let snappedYear = days > 2 ? todayYear - 1 : todayYear
        // A leap day cannot move to a common year; leave such input alone.
        comps.year = snappedYear
        guard let snapped = calendar.date(from: comps),
              calendar.component(.month, from: snapped) == parts.month,
              calendar.component(.day, from: snapped) == parts.day
        else { return raw }

        return "\(snappedYear.zeroPadded(4))-\(parts.month.zeroPadded(2))-\(parts.day.zeroPadded(2))"
    }

    /// Corrects a hallucinated year using the "payment time ≈ extraction time" invariant — given a
    /// partial `M/D`, models often fill in a training-distribution year instead of today's. The window is
    /// asymmetric: a future date is almost always a wrong year, so only 2 days of timezone slack are
    /// allowed before year - 1, while a past date stays plausible for months, so year + 1 applies only
    /// beyond 330 days back. Unparseable or out-of-range input is returned unchanged.
    static func normalizeYear(
        _ raw: String,
        today: Date,
        calendar: Calendar = .current
    ) -> String {
        guard let parts = dateParts(raw) else { return raw }
        let (year, month, day) = (parts.year, parts.month, parts.day)

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        guard let candidate = calendar.date(from: comps) else { return raw }

        let todayStart = calendar.startOfDay(for: today)
        let candidateStart = calendar.startOfDay(for: candidate)
        let days = calendar.dateComponents([.day], from: todayStart, to: candidateStart).day ?? 0

        var adjustedYear = year
        if days > 2 {
            adjustedYear -= 1
        } else if days < -330 {
            adjustedYear += 1
        }

        return "\(adjustedYear.zeroPadded(4))-\(month.zeroPadded(2))-\(day.zeroPadded(2))"
    }

    static func normalize(
        _ extraction: PaymentExtraction,
        today: Date = .now,
        calendar: Calendar = .current,
        ocrText: String? = nil
    ) -> PaymentExtraction {
        // Drop hallucinated dates if OCR text has no date token
        let dropDates = ocrText.map { !hasDateToken($0) } ?? false
        // Discard the model's year outright when the text never stated one.
        let yearUnstated = ocrText.map { !hasExplicitYear($0) } ?? false
        let cleaned = extraction.transactions.compactMap { trans -> PaymentTransaction? in
            if looksLikeExampleLeak(trans) { return nil }
            var named = trans
            if isCardholderGreeting(named.merchant, sourceText: ocrText) { named.merchant = "" }
            let listed = droppingNonSpendingItems(droppingExampleItems(named))
            var t = foldingRestatedItem(listed, sourceText: ocrText)
            if !dropDates, let ocrText {
                t.date = resolvedDate(
                    t, sourceText: ocrText, transactionCount: extraction.transactions.count,
                    today: today, calendar: calendar
                )
            }
            if dropDates {
                t.date = ""
            } else if yearUnstated {
                t.date = snapYearToNearest(t.date, today: today, calendar: calendar)
            } else {
                t.date = normalizeYear(t.date, today: today, calendar: calendar)
            }
            let raw = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            if PaymentText.isCardIssuerName(raw) {
                t.merchant = ""
            } else if let mapped = paymentProviderNormalization[raw.uppercased()] {
                t.merchant = mapped
            }
            return t
        }
        return PaymentExtraction(transactions: droppingRedundantTransactions(cleaned))
    }
}
