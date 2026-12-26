import Foundation
import SwiftData
import Testing
@testable import SnapLedger

@MainActor
@Suite(.serialized)
struct ReviewQueueTests {
    private func makeContext() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(AppSchema.models),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ))
    }

    @Test func countsEntriesInReviewAndFailedItems() throws {
        let context = try makeContext()
        let dismissed = ParsedEntry(date: .now, amount: 100, merchant: "저장됨")
        dismissed.status = .dismissed
        context.insert(dismissed)
        context.insert(ParsedEntry(date: .now, amount: 100, merchant: "검토 중"))
        for state in [PendingImageState.queued, .processing, .done, .failed] {
            context.insert(PendingImage(filename: "\(state.rawValue).jpg", state: state))
        }
        try context.save()

        #expect(try ReviewQueue.count(in: context) == 2)
    }
}
