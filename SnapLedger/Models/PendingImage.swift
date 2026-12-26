import Foundation
import SwiftData

enum PendingImageState: String, Codable, Sendable {
    case queued
    case processing
    case done
    case failed
}

@Model
final class PendingImage {
    var id: UUID
    var filename: String
    var receivedAt: Date
    var state: PendingImageState
    var failureMessage: String?
    /// Set when the item was read but held no payment, so trying again gives the same answer.
    var foundNoPayment: Bool = false
    /// Set for intent text: when no payment is found, the row and its file are removed instead of failing.
    var discardsWhenNothingFound: Bool = false
    /// Set once a failed extraction was tried again without the user asking.
    var autoRetried: Bool = false

    init(
        id: UUID = UUID(),
        filename: String,
        receivedAt: Date = .now,
        state: PendingImageState = .queued,
        failureMessage: String? = nil,
        discardsWhenNothingFound: Bool = false
    ) {
        self.id = id
        self.filename = filename
        self.receivedAt = receivedAt
        self.state = state
        self.failureMessage = failureMessage
        self.discardsWhenNothingFound = discardsWhenNothingFound
    }

    /// Whether a failed item is worth another try.
    var isRetryable: Bool {
        !foundNoPayment && !Self.earlierNoPaymentMessages.contains(failureMessage ?? "")
    }

    /// Versions up to 1.6 recorded a missing payment only as one of these messages.
    private static let earlierNoPaymentMessages: Set<String> = [
        "이미지에서 결제 정보를 찾지 못했어요.",
        "텍스트에서 결제 정보를 찾지 못했어요.",
    ]
}
