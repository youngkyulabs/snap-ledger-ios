import CloudKit

/// iCloud account state behind the synced store.
enum ICloudAccount {
    static let containerID = "iCloud.com.youngkyu.snapledger"

    /// The account status, or `couldNotDetermine` when it cannot be read.
    static func status() async -> CKAccountStatus {
        (try? await CKContainer(identifier: containerID).accountStatus()) ?? .couldNotDetermine
    }

    /// Whether nothing syncs for now. A temporary or unknown state does not count, so it raises no false alarm.
    static func isSyncOff(_ status: CKAccountStatus) -> Bool {
        status == .noAccount || status == .restricted
    }
}
