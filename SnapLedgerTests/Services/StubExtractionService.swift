@testable import SnapLedger

struct StubExtractionService: ExtractionService {
    let result: PaymentExtraction
    let isAvailable: Bool

    init(result: PaymentExtraction, isAvailable: Bool = true) {
        self.result = result
        self.isAvailable = isAvailable
    }

    func extract(from text: String) async throws -> PaymentExtraction {
        result
    }
}
