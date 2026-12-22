import Testing
@testable import SnapLedger

@MainActor
struct PendingImageTests {
    @Test(arguments: [nil, "invalidImage"])
    func failureWithAnotherCauseIsRetryable(message: String?) {
        #expect(PendingImage(filename: "a.jpg", state: .failed, failureMessage: message).isRetryable)
    }

    /// Rows that failed before `foundNoPayment` existed only hold the message.
    @Test(arguments: ["이미지에서 결제 정보를 찾지 못했어요.", "텍스트에서 결제 정보를 찾지 못했어요."])
    func noPaymentRowStoredByEarlierVersionIsNotRetryable(message: String) {
        #expect(!PendingImage(filename: "a.jpg", state: .failed, failureMessage: message).isRetryable)
    }
}
