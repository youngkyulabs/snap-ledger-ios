import Foundation

extension FoundationModelsExtractionService {
    /// A date written as 2026-11-24, 11/24, 11.24 or 11월 24일; the year groups are set only for the first form.
    /// A bare 11.24 must end at a space, bracket or comma, so "4.5%" and "1.5L" are not read as dates.
    private static let sourceDatePattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<!\d)(?:((?:19|20)\d{2})[-./](\d{1,2})[-./](\d{1,2})(?![\d,])|(\d{1,2})[-./](\d{1,2})(?=[\s(),]|$)(?!\s*%)|(\d{1,2})\s*월\s*(\d{1,2})\s*일)"#
    )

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

    /// The date written next to a payment's amount (its line or the two below), or else the text's only date.
    static func sourceDate(amount: Int, sourceText: String, year: Int) -> String? {
        let lines = sourceText.components(separatedBy: .newlines)
        for index in CandidateHeuristics.amountLineIndices(amount: amount, lines: lines) {
            for line in lines[index..<min(index + 3, lines.count)] {
                if let date = sourceDates(in: line, year: year).first { return date }
            }
        }
        let dates = Set(sourceDates(in: sourceText, year: year))
        return dates.count == 1 ? dates.first : nil
    }
}
