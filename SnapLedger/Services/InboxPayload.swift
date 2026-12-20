import Foundation

/// Classifies inbox files dropped by the share extension.
///
/// Images go through OCR; shared text is already text and skips it.
enum InboxPayload {
    /// Extension used by the share extension when it writes shared text.
    static let textExtension = "txt"
    /// Cap on text written to the inbox; keeps whole articles out of extraction.
    static let maxTextLength = 2_000

    static func isText(filename: String) -> Bool {
        (filename as NSString).pathExtension.lowercased() == textExtension
    }

    /// Trimmed text capped at `maxTextLength`, or nil when nothing is left.
    static func clippedText(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxTextLength))
    }

    static func readText(at url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }
}
