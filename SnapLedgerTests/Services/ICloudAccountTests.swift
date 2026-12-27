import CloudKit
import Testing
@testable import SnapLedger

@MainActor
struct ICloudAccountTests {
    @Test(arguments: [
        (CKAccountStatus.available, false),
        (.noAccount, true),
        (.restricted, true),
        (.temporarilyUnavailable, false),
        (.couldNotDetermine, false),
    ])
    func syncIsOffOnlyWithoutAUsableAccount(status: CKAccountStatus, expected: Bool) {
        #expect(ICloudAccount.isSyncOff(status) == expected)
    }
}
