#if DEBUG
/// Guard preventing sample seeding while signed into iCloud.
enum SampleDataSeedGate {
    /// Returns true only when no iCloud account can receive the sample data.
    static func canSeedWithoutICloudPollution() async -> Bool {
        ICloudAccount.isSyncOff(await ICloudAccount.status())
    }
}
#endif
