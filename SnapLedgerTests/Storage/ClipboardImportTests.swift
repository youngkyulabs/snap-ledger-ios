import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SnapLedger

@Suite
struct ClipboardImportTests {
    private func withBoard(_ body: (UIPasteboard) -> Void) {
        let board = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: board.name) }
        body(board)
    }

    private func makeImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    private func files(_ outcome: ClipboardImport.Outcome) -> [ClipboardImport.File] {
        if case .files(let files) = outcome { return files }
        return []
    }

    @Test func textBecomesTrimmedTxtFile() {
        withBoard { board in
            board.string = "  신한카드 5,000원 일시불 스타벅스\n"

            let read = files(ClipboardImport.read(from: board))

            #expect(read.map(\.fileExtension) == ["txt"])
            #expect(read.first.flatMap { String(bytes: $0.data, encoding: .utf8) } == "신한카드 5,000원 일시불 스타벅스")
        }
    }

    @Test func imageWinsOverText() {
        withBoard { board in
            let item: [String: Any] = [
                UTType.png.identifier: makeImage(),
                UTType.utf8PlainText.identifier: "스타벅스 5,000원",
            ]
            board.setItems([item])

            #expect(files(ClipboardImport.read(from: board)).map(\.fileExtension) == ["png"])
        }
    }

    @Test func blankTextYieldsNothing() {
        withBoard { board in
            board.string = " \n "

            #expect(ClipboardImport.read(from: board) == .nothing)
        }
    }

    @Test func emptyBoardYieldsNothing() {
        withBoard { board in
            #expect(ClipboardImport.read(from: board) == .nothing)
        }
    }
}
