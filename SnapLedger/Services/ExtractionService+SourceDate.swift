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

    /// The date written next to a payment's amount (its line, or also `linesBelow` lines under it), or else the text's
    /// only date. Nil when the amount's lines disagree.
    static func sourceDate(amount: Int, sourceText: String, year: Int, linesBelow: Int) -> String? {
        let lines = sourceText.components(separatedBy: .newlines)
        let anchored = CandidateHeuristics.amountLineIndices(amount: amount, lines: lines).compactMap { index in
            lines[index..<min(index + 1 + linesBelow, lines.count)].lazy
                .compactMap { sourceDates(in: $0, year: year).first }.first
        }
        let dates = Set(anchored.isEmpty ? sourceDates(in: sourceText, year: year) : anchored)
        return dates.count == 1 ? dates.first : nil
    }
}
