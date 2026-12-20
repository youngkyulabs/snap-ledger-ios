import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SnapLedger

@Suite
struct ClipboardImportTests {
    private func makeBoard() -> UIPasteboard {
        UIPasteboard.withUniqueName()
    }

    private func makeImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    @Test func textBecomesTrimmedTxtFile() {
        let board = makeBoard()
        board.string = "  신한카드 5,000원 일시불 스타벅스\n"

        let files = ClipboardImport.read(from: board)

        #expect(files.map(\.fileExtension) == ["txt"])
        #expect(files.first.flatMap { String(bytes: $0.data, encoding: .utf8) } == "신한카드 5,000원 일시불 스타벅스")
    }

    @Test func imageWinsOverText() {
        let board = makeBoard()
        let item: [String: Any] = [
            UTType.png.identifier: makeImage(),
            UTType.utf8PlainText.identifier: "스타벅스 5,000원",
        ]
        board.setItems([item])

        let files = ClipboardImport.read(from: board)

        #expect(files.map(\.fileExtension) == ["png"])
    }

    @Test func blankTextYieldsNothing() {
        let board = makeBoard()
        board.string = " \n "

        #expect(ClipboardImport.read(from: board).isEmpty)
    }

    @Test func emptyBoardYieldsNothing() {
        #expect(ClipboardImport.read(from: makeBoard()).isEmpty)
    }
}
