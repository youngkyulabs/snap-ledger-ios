import Foundation

nonisolated enum ClipboardExporter {
    static func tsv(rows: [[String]]) -> String {
        rows
            .map { row in row.map(sanitize).joined(separator: "\t") }
            .joined(separator: "\n")
    }

    static func html(rows: [[String]], hasHeader: Bool) -> String {
        guard !rows.isEmpty else { return "" }
        let head = hasHeader ? "<thead>\(htmlRow(rows[0], cell: "th"))</thead>" : ""
        let body = rows.dropFirst(hasHeader ? 1 : 0).map { htmlRow($0, cell: "td") }.joined()
        return "<table>\(head)<tbody>\(body)</tbody></table>"
    }

    private static func htmlRow(_ fields: [String], cell tag: String) -> String {
        "<tr>" + fields.map { "<\(tag)>\(htmlEscape($0))</\(tag)>" }.joined() + "</tr>"
    }

    private static func htmlEscape(_ field: String) -> String {
        var s = field
        s = s.replacingOccurrences(of: "&", with: "&amp;")
        s = s.replacingOccurrences(of: "<", with: "&lt;")
        s = s.replacingOccurrences(of: ">", with: "&gt;")
        s = s.replacingOccurrences(of: "\"", with: "&quot;")
        s = s.replacingOccurrences(of: "\r\n", with: "<br>")
        s = s.replacingOccurrences(of: "\n", with: "<br>")
        s = s.replacingOccurrences(of: "\r", with: "<br>")
        return s
    }

    private static func sanitize(_ field: String) -> String {
        var s = field
        s = s.replacingOccurrences(of: "\t", with: " ")
        s = s.replacingOccurrences(of: "\r\n", with: " ")
        s = s.replacingOccurrences(of: "\n", with: " ")
        s = s.replacingOccurrences(of: "\r", with: " ")
        return s
    }
}
