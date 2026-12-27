import Foundation
import OSLog
import SwiftData

private let log = Logger(subsystem: "com.youngkyu.snapledger", category: "pending")

/// Drain bookkeeping shared by every processor in the process.
@MainActor
final class DrainState {
    static let shared = DrainState()
    /// Prevents concurrent drain executions.
    var isDraining = false
    /// Set when a drain is requested while one is running, so the running drain loops once more.
    var rerunRequested = false
    /// Images currently inside `process`; requeue leaves these alone.
    var inFlight: Set<UUID> = []
}

@MainActor
struct PendingProcessor {
    let inboxURL: URL
    let ocrService: any OCRService
    let extractionService: any ExtractionService
    let categoryLearner: CategoryLearner
    var drainState: DrainState = .shared

    static func make(in context: ModelContext) -> PendingProcessor {
        PendingProcessor(
            inboxURL: AppGroup.inboxURL,
            ocrService: VisionKitOCRService(),
            extractionService: FoundationModelsExtractionService(
                customGuide: AppSettings.currentGuide(in: context),
                categories: AppSettings.currentCategories(in: context)
            ),
            categoryLearner: CategoryLearner()
        )
    }

    func drain(in context: ModelContext) async {
        guard extractionService.isAvailable else {
            log.info("drain skipped: extraction service unavailable")
            return
        }
        if drainState.isDraining {
            log.info("drain already running: rerun requested")
            drainState.rerunRequested = true
            return
        }
        drainState.isDraining = true
        defer { drainState.isDraining = false }

        repeat {
            drainState.rerunRequested = false
            await drainOnce(in: context)
        } while drainState.rerunRequested && !Task.isCancelled
    }

    private func drainOnce(in context: ModelContext) async {
        reconcileInbox(in: context)
        requeueStaleProcessing(in: context)
        let all: [PendingImage]
        do {
            all = try context.fetch(FetchDescriptor<PendingImage>())
        } catch {
            log.error("drain fetch failed: \(String(describing: error))")
            return
        }
        for pending in all where pending.state == .queued {
            // A BGTask expiry cancels the drain; leave the rest queued for the next run.
            if Task.isCancelled { break }
            await process(pending, in: context)
        }
        cleanupResolvedImages(in: context)
    }

    /// Requeues stale processing images to queued state.
    func requeueStaleProcessing(in context: ModelContext) {
        let stale: [PendingImage]
        do {
            stale = try context.fetch(FetchDescriptor<PendingImage>())
                .filter { $0.state == .processing && !drainState.inFlight.contains($0.id) }
        } catch {
            log.error("requeue fetch failed: \(String(describing: error))")
            return
        }
        guard !stale.isEmpty else { return }
        for pending in stale {
            pending.state = .queued
            pending.failureMessage = nil
        }
        try? context.save()
    }

    /// Queues each failed extraction again, one time per item. Returns whether anything was queued.
    func requeueFailedOnce(in context: ModelContext) -> Bool {
        let failed: [PendingImage]
        do {
            failed = try context.fetch(FetchDescriptor<PendingImage>())
                .filter { $0.state == .failed && $0.isRetryable && !$0.autoRetried }
        } catch {
            log.error("auto retry fetch failed: \(String(describing: error))")
            return false
        }
        guard !failed.isEmpty else { return false }
        for pending in failed {
            pending.autoRetried = true
            pending.state = .queued
            pending.failureMessage = nil
        }
        try? context.save()
        return true
    }

    /// Removes completed inbox images no longer referenced by pending entries.
    func cleanupResolvedImages(in context: ModelContext) {
        let parsedEntries: [ParsedEntry]
        let dones: [PendingImage]
        do {
            parsedEntries = try context.fetch(FetchDescriptor<ParsedEntry>())
            dones = try context.fetch(FetchDescriptor<PendingImage>()).filter { $0.state == .done }
        } catch {
            log.error("cleanup fetch failed: \(String(describing: error))")
            return
        }
        let referenced = Set(
            parsedEntries
                .filter { $0.status == .pending }
                .compactMap(\.sourceImagePath)
        )
        var changed = false
        for done in dones where !referenced.contains(done.filename) {
            let url = inboxURL.appendingPathComponent(done.filename)
            try? FileManager.default.removeItem(at: url)
            context.delete(done)
            changed = true
        }
        if changed {
            try? context.save()
        }
    }

    /// Deletes entries already saved or removed from review. Called before any screen can hold one.
    static func deleteDismissedEntries(in context: ModelContext) throws {
        let dismissed = try context.fetch(FetchDescriptor<ParsedEntry>()).filter { $0.status == .dismissed }
        guard !dismissed.isEmpty else { return }
        dismissed.forEach { context.delete($0) }
        try context.save()
    }

    func reconcileInbox(in context: ModelContext) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: inboxURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
        ) else {
            return
        }
        let existingNames: [String]
        do {
            existingNames = try context.fetch(FetchDescriptor<PendingImage>()).map(\.filename)
        } catch {
            // Treating a failed read as empty would add a second row for every file.
            log.error("reconcile fetch failed: \(String(describing: error))")
            return
        }
        let existing = Set(existingNames)
        var inserted = false
        for url in entries {
            let isRegularFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false
            guard isRegularFile else { continue }
            let name = url.lastPathComponent
            guard !existing.contains(name) else { continue }
            context.insert(PendingImage(filename: name))
            inserted = true
        }
        if inserted {
            try? context.save()
        }
    }

    func process(_ pending: PendingImage, in context: ModelContext) async {
        // Captured once: the row may be deleted below.
        let id = pending.id
        drainState.inFlight.insert(id)
        defer { drainState.inFlight.remove(id) }
        pending.state = .processing
        try? context.save()

        let sourceURL = inboxURL.appendingPathComponent(pending.filename)
        let isText = InboxPayload.isText(filename: pending.filename)
        var inserted: [ParsedEntry] = []
        do {
            // Shared text is already text; only images need OCR.
            let sourceText = isText
                ? try InboxPayload.readText(at: sourceURL)
                : try await ocrService.recognize(imageURL: sourceURL)
            // OCR does not observe cancellation; stop here before starting a model request.
            try Task.checkCancellation()
            // Skip extraction if no payment signals are detected in the source text
            let extraction: PaymentExtraction
            if CandidateHeuristics.hasPaymentSignal(sourceText) {
                extraction = isText
                    ? try await extractionService.extractSharedText(sourceText)
                    : try await extractionService.extract(from: sourceText)
            } else {
                log.info("skipping extraction: no payment signal in source text")
                extraction = PaymentExtraction(transactions: [])
            }
            let enriched = CandidateHeuristics.enrich(extraction, ocrText: sourceText)
            if enriched.isEmpty {
                if pending.discardsWhenNothingFound {
                    discard(pending, at: sourceURL, in: context)
                    return
                }
                // Mark as failed if no transactions were extracted
                pending.state = .failed
                pending.foundNoPayment = true
                try context.save()
                return
            }
            let entries = makeEntries(
                from: enriched, sourceFilename: pending.filename, in: context
            )
            for entry in entries {
                context.insert(entry)
            }
            inserted = entries
            pending.state = .done
            try context.save()
        } catch {
            // Undo only this item's inserts; the shared context may hold unrelated edits.
            for entry in inserted {
                context.delete(entry)
            }
            // Judge by the task, not the error type: a cancelled request may surface as any error.
            if Task.isCancelled {
                pending.state = .queued
                pending.failureMessage = nil
            } else {
                pending.state = .failed
                pending.failureMessage = String(describing: error)
            }
            try? context.save()
        }
    }

    /// Removes the row before its file, so a failed save cannot leave a row without a file.
    private func discard(_ pending: PendingImage, at url: URL, in context: ModelContext) {
        context.delete(pending)
        do {
            try context.save()
            try? FileManager.default.removeItem(at: url)
        } catch {
            log.error("discard save failed: \(String(describing: error))")
        }
    }

    func makeEntries(
        from enriched: [EnrichedTransaction],
        sourceFilename: String,
        in context: ModelContext
    ) -> [ParsedEntry] {
        let presets = AppSettings.currentCategories(in: context)
        return enriched.flatMap { et in
            entries(for: et, sourceFilename: sourceFilename, presets: presets, in: context)
        }
    }

    private func entries(
        for enriched: EnrichedTransaction,
        sourceFilename: String,
        presets: [String],
        in context: ModelContext
    ) -> [ParsedEntry] {
        let txn = enriched.base
        let parsedDate = ExtractionRules.parseDate(txn.date) ?? .now
        let trimmedExtractionCategory: String? = {
            let v = txn.category.trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? nil : v
        }()
        // A learned category counts only while it is one of the current presets.
        func category(learnedFor merchant: String, otherwise fallback: String?) -> String? {
            CandidateAutoFill.category(
                learned: try? categoryLearner.category(for: merchant, in: context),
                extracted: fallback,
                presets: presets
            )
        }
        // Items keep the model's merchant, since it becomes part of each entry's name.
        let merchant = txn.items.isEmpty
            ? CandidateAutoFill.merchant(current: txn.merchant, candidates: enriched.merchantCandidates)
            : txn.merchant
        let categoryForRow = category(learnedFor: merchant, otherwise: trimmedExtractionCategory)

        if txn.items.isEmpty {
            let filledAmount = CandidateAutoFill.amount(
                current: txn.amount, candidates: enriched.amountCandidates
            )
            return [
                ParsedEntry(
                    date: parsedDate,
                    amount: filledAmount,
                    merchant: merchant,
                    category: categoryForRow,
                    sourceImagePath: sourceFilename,
                    merchantCandidates: enriched.merchantCandidates,
                    amountCandidates: enriched.amountCandidates
                ),
            ]
        }
        return txn.items.map { item in
            let itemMerchant = "\(merchant) - \(item.name)"
            return ParsedEntry(
                date: parsedDate,
                amount: item.amount,
                merchant: itemMerchant,
                category: category(learnedFor: itemMerchant, otherwise: categoryForRow),
                sourceImagePath: sourceFilename,
                merchantCandidates: enriched.merchantCandidates,
                amountCandidates: enriched.amountCandidates
            )
        }
    }
}
