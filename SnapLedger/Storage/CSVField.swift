import Foundation

/// Escapes CSV fields containing commas, quotes, or newlines.
enum CSVField {
    static func escape(_ field: String) -> String {
        // `isNewline` also covers CRLF, which Swift reads as one character.
        if field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }
}
