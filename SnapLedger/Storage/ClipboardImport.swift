import UIKit

/// Reads what the + menu's paste imports into the inbox: images first, else text.
enum ClipboardImport {
    struct File: Equatable {
        let data: Data
        let fileExtension: String
    }

    enum Outcome: Equatable {
        case files([File])
        case nothing
        /// The pasteboard has content but returned none, as when the paste prompt is denied.
        case unreadable
    }

    /// `has*` checks run first because they do not trigger the paste prompt.
    static func read(from board: UIPasteboard = .general) -> Outcome {
        if board.hasImages {
            guard let images = board.images ?? board.image.map({ [$0] }) else { return .unreadable }
            let files = images.compactMap(imageFile)
            if !files.isEmpty { return .files(files) }
        }
        if board.hasStrings {
            guard let string = board.string else { return .unreadable }
            if let text = InboxPayload.clippedText(string) {
                return .files([File(data: Data(text.utf8), fileExtension: InboxPayload.textExtension)])
            }
        }
        return .nothing
    }

    private static func imageFile(_ image: UIImage) -> File? {
        if let png = image.pngData() { return File(data: png, fileExtension: "png") }
        if let jpeg = image.jpegData(compressionQuality: 0.95) { return File(data: jpeg, fileExtension: "jpg") }
        return nil
    }
}
