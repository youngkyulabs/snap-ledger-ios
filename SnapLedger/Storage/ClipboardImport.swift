import UIKit

/// Reads what the + menu's paste imports into the inbox: images first, else text.
enum ClipboardImport {
    struct File {
        let data: Data
        let fileExtension: String
    }

    /// `has*` checks run first because they do not trigger the paste prompt.
    static func read(from board: UIPasteboard = .general) -> [File] {
        if board.hasImages {
            let images = board.images ?? board.image.map { [$0] } ?? []
            let files = images.compactMap(imageFile)
            if !files.isEmpty { return files }
        }
        if board.hasStrings, let text = board.string.flatMap(InboxPayload.clippedText) {
            return [File(data: Data(text.utf8), fileExtension: InboxPayload.textExtension)]
        }
        return []
    }

    private static func imageFile(_ image: UIImage) -> File? {
        if let png = image.pngData() { return File(data: png, fileExtension: "png") }
        if let jpeg = image.jpegData(compressionQuality: 0.95) { return File(data: jpeg, fileExtension: "jpg") }
        return nil
    }
}
