import SwiftData

/// What waits for the user in the Review tab: extracted entries plus items that could not be processed.
enum ReviewQueue {
    static func count(entries: [ParsedEntry], items: [PendingImage]) -> Int {
        entries.count { $0.status == .pending } + items.count { $0.state == .failed }
    }

    static func count(in context: ModelContext) throws -> Int {
        try count(
            entries: context.fetch(FetchDescriptor<ParsedEntry>()),
            items: context.fetch(FetchDescriptor<PendingImage>())
        )
    }
}
