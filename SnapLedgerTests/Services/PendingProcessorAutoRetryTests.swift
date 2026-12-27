import Foundation
import SwiftData
import Testing
@testable import SnapLedger

@MainActor
@Suite(.serialized)
struct PendingProcessorAutoRetryTests {
    private let context: ModelContext
    private let processor: PendingProcessor

    init() throws {
        context = ModelContext(try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
        processor = PendingProcessor(
            inboxURL: FileManager.default.temporaryDirectory,
            ocrService: StubOCRService(),
            extractionService: StubExtractionService(result: PaymentExtraction(transactions: [])),
            categoryLearner: CategoryLearner(),
            drainState: DrainState()
        )
    }

    private func insertFailed(foundNoPayment: Bool = false) throws -> PendingImage {
        let pending = PendingImage(filename: "a.txt", state: .failed, failureMessage: "rateLimited")
        pending.foundNoPayment = foundNoPayment
        context.insert(pending)
        try context.save()
        return pending
    }

    @Test func failedExtractionIsQueuedAgainOnlyOnce() throws {
        let pending = try insertFailed()

        #expect(processor.requeueFailedOnce(in: context))
        #expect(pending.state == .queued)
        #expect(pending.failureMessage == nil)

        // It failed again.
        pending.state = .failed
        #expect(!processor.requeueFailedOnce(in: context))
        #expect(pending.state == .failed)
    }

    @Test func itemWithoutAPaymentIsNotQueuedAgain() throws {
        let pending = try insertFailed(foundNoPayment: true)

        #expect(!processor.requeueFailedOnce(in: context))
        #expect(pending.state == .failed)
    }
}
