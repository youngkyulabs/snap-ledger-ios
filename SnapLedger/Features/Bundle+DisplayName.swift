import Foundation

extension Bundle {
    /// App name as the home screen and system Settings show it.
    var displayName: String {
        object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "SnapLedger"
    }
}
