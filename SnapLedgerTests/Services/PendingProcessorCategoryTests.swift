import Foundation
import Testing
import SwiftData
@testable import SnapLedger

/// Verifies learned category resolution rules.
@MainActor
@Suite(.serialized)
struct PendingProcessorCategoryTests {
    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: PendingImage.self, ParsedEntry.self, SavedEntry.self,
            MerchantCategory.self, AppSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    private func makeInbox() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("inbox-\(UUID()).d", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeFakeImage(_ name: String, in folder: URL) throws -> String {
        let url = folder.appendingPathComponent(name)
        try Data([0xFF, 0xD8]).write(to: url)
        return name
    }

    /// Learned category in presets takes precedence.
    @Test func learnedCategoryOverridesExtractionCategory() async throws {
        let ctx = ModelContext(try makeContainer())
        let inbox = try makeInbox()
        let filename = try writeFakeImage("gs.jpg", in: inbox)

        try CategoryLearner().learn(merchant: "GS25", category: "카페", in: ctx)

        let pending = PendingImage(filename: filename)
        ctx.insert(pending)
        try ctx.save()

        let extraction = PaymentExtraction(transactions: [
            PaymentTransaction(
                date: "2026-05-17", amount: 3000,
                merchant: "GS25", category: "기타", items: []
            ),
        ])
        let processor = PendingProcessor(
            inboxURL: inbox,
            ocrService: StubOCRService(text: "5,000원 일시불"),
            extractionService: StubExtractionService(result: extraction),
            categoryLearner: CategoryLearner()
        )
        await processor.process(pending, in: ctx)

        let parsed = try ctx.fetch(FetchDescriptor<ParsedEntry>())
        #expect(parsed.first?.category == "카페")
    }

    /// Off-preset learned categories fallback to extracted value.
    @Test func offPresetLearnedCategoryFallsBackToExtraction() async throws {
        let ctx = ModelContext(try makeContainer())
        let inbox = try makeInbox()
        let filename = try writeFakeImage("gs2.jpg", in: inbox)

        try CategoryLearner().learn(merchant: "GS25", category: "편의점", in: ctx)

        let pending = PendingImage(filename: filename)
        ctx.insert(pending)
        try ctx.save()

        let extraction = PaymentExtraction(transactions: [
            PaymentTransaction(
                date: "2026-05-17", amount: 3000,
                merchant: "GS25", category: "기타", items: []
            ),
        ])
        let processor = PendingProcessor(
            inboxURL: inbox,
            ocrService: StubOCRService(text: "5,000원 일시불"),
            extractionService: StubExtractionService(result: extraction),
            categoryLearner: CategoryLearner()
        )
        await processor.process(pending, in: ctx)

        let parsed = try ctx.fetch(FetchDescriptor<ParsedEntry>())
        #expect(parsed.first?.category == "기타")
    }

    /// Confirming "이마트 - 우유" teaches that name, so the item's own name is looked up before the merchant's.
    @Test func receiptItemsUseTheirOwnLearnedCategoryBeforeTheMerchants() throws {
        let ctx = ModelContext(try makeContainer())
        try CategoryLearner().learn(merchant: "이마트 - 우유", category: "식비", in: ctx)
        try CategoryLearner().learn(merchant: "이마트", category: "생활", in: ctx)
        let receipt = EnrichedTransaction(
            base: PaymentTransaction(
                date: "2026-05-17", amount: 5000, merchant: "이마트", category: "기타",
                items: [PaymentLineItem(name: "우유", amount: 3000), PaymentLineItem(name: "세제", amount: 2000)]
            ),
            merchantCandidates: [], amountCandidates: []
        )
        let processor = PendingProcessor(
            inboxURL: try makeInbox(),
            ocrService: StubOCRService(),
            extractionService: StubExtractionService(result: PaymentExtraction(transactions: [])),
            categoryLearner: CategoryLearner()
        )

        let entries = processor.makeEntries(from: [receipt], sourceFilename: "r.jpg", in: ctx)

        #expect(entries.map(\.category) == ["식비", "생활"])
    }

    private func entries(for transaction: EnrichedTransaction, in ctx: ModelContext) throws -> [ParsedEntry] {
        PendingProcessor(
            inboxURL: try makeInbox(),
            ocrService: StubOCRService(),
            extractionService: StubExtractionService(result: PaymentExtraction(transactions: [])),
            categoryLearner: CategoryLearner()
        ).makeEntries(from: [transaction], sourceFilename: "r.jpg", in: ctx)
    }

    /// The model often leaves the merchant to the text's candidates, so the filled-in name must be looked up.
    @Test(arguments: [("카페", "카페"), ("편의점", "기타")])
    func aFilledInMerchantUsesItsLearnedCategoryWhenItIsAPreset(learned: String, expected: String) throws {
        let ctx = ModelContext(try makeContainer())
        try CategoryLearner().learn(merchant: "스타벅스", category: learned, in: ctx)
        let transaction = EnrichedTransaction(
            base: PaymentTransaction(date: "2026-05-17", amount: 5000, merchant: "", category: "기타", items: []),
            merchantCandidates: ["스타벅스"], amountCandidates: [5000]
        )

        let entry = try #require(try entries(for: transaction, in: ctx).first)

        #expect(entry.merchant == "스타벅스")
        #expect(entry.category == expected)
    }

    @Test func itemsOfAnUnreadMerchantKeepTheModelsCategory() throws {
        let ctx = ModelContext(try makeContainer())
        try CategoryLearner().learn(merchant: "이마트", category: "생활", in: ctx)
        let transaction = EnrichedTransaction(
            base: PaymentTransaction(
                date: "2026-05-17", amount: 5000, merchant: "", category: "기타",
                items: [PaymentLineItem(name: "우유", amount: 3000), PaymentLineItem(name: "세제", amount: 2000)]
            ),
            merchantCandidates: ["이마트"], amountCandidates: []
        )

        let made = try entries(for: transaction, in: ctx)

        #expect(made.map(\.merchant) == [" - 우유", " - 세제"])
        #expect(made.map(\.category) == ["기타", "기타"])
    }
}
