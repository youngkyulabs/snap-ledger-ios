import AppIntents
import SwiftUI
import SwiftData
import OSLog

@main
struct SnapLedgerApp: App {
    let modelContainer: ModelContainer

    init() {
        // Use in-memory container when running unit tests.
        if Self.isRunningUnitTests {
            let container = Self.makeInMemoryContainer()
            modelContainer = container
            Self.provideToIntents(container)
            return
        }

        // 1) Snapshot legacy unmigrated data.
        let legacy = CloudStoreMigration.snapshotLegacyIfNeeded()

        // 2) Initialize two-store ModelContainer.
        let container = Self.makeContainer()

        // 3) Migrate legacy snapshot data into new stores.
        if let legacy {
            CloudStoreMigration.run(legacy, in: container)
        }

        // 4) Prepare local rows before any screen reads them.
        Self.prepareLocalStore(container.mainContext)

        modelContainer = container
        Self.provideToIntents(container)
        BackgroundRefresh.register(modelContainer: container)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if SampleDataLaunchSeeding.isRequested {
                SeededLaunchView()
            } else {
                ContentView()
            }
            #else
            ContentView()
            #endif
        }
        .modelContainer(modelContainer)
    }
}

private extension SnapLedgerApp {
    static let logger = Logger(subsystem: "com.youngkyu.snapledger", category: "app")

    /// Returns whether unit tests are currently running.
    static var isRunningUnitTests: Bool {
        NSClassFromString("XCTestCase") != nil
    }

    /// Intents run in this process and resolve this container through `@Dependency`, cloud store included.
    static func provideToIntents(_ container: ModelContainer) {
        // The SDK declares `shared` nonisolated(unsafe); this runs once from App.init, before any intent.
        unsafe AppDependencyManager.shared.add(dependency: container)
    }

    /// Creates the settings row on first launch and drops review entries that are already resolved.
    static func prepareLocalStore(_ context: ModelContext) {
        do {
            _ = try AppSettings.fetchOrCreate(in: context)
            try PendingProcessor.deleteDismissedEntries(in: context)
        } catch {
            logger.error("Local store preparation failed: \(String(describing: error))")
        }
    }

    /// Creates an in-memory ModelContainer for unit testing.
    static func makeInMemoryContainer() -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: Schema(AppSchema.models), configurations: config)
        } catch {
            fatalError("Could not create in-memory test ModelContainer: \(error)")
        }
    }

    /// Creates a two-store ModelContainer with CloudKit sync, falling back to local storage.
    static func makeContainer() -> ModelContainer {
        // Local store stays unnamed so existing users' default.store is reused (naming it orphans their data).
        let local = ModelConfiguration(
            schema: Schema(AppSchema.localModels),
            groupContainer: .identifier(AppGroup.identifier),
            cloudKitDatabase: .none
        )

        // Cloud store must stay at this App Group location in both primary and fallback, or migrated data is stranded.
        let cloud = ModelConfiguration(
            "cloud",
            schema: Schema(AppSchema.cloudModels),
            groupContainer: .identifier(AppGroup.identifier),
            cloudKitDatabase: .private(ICloudAccount.containerID)
        )

        // Primary attempt: initialize container with CloudKit sync.
        do {
            return try ModelContainer(for: Schema(AppSchema.models), configurations: local, cloud)
        } catch {
            // Public, since interpolated strings are redacted by default and this is the only trace of the cause.
            logger.error("CloudKit container failed, retrying local-only: \(String(describing: error), privacy: .public)")
        }

        // Fallback attempt: initialize container as local-only store.
        logger.warning("CloudKit 컨테이너 초기화 실패 — 로컬 전용 폴백으로 재시도합니다.")
        let cloudFallback = ModelConfiguration(
            "cloud",
            schema: Schema(AppSchema.cloudModels),
            groupContainer: .identifier(AppGroup.identifier),
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(
                for: Schema(AppSchema.models),
                configurations: local, cloudFallback
            )
            logger.info("로컬 전용 폴백 컨테이너로 실행 중 (동기화 비활성).")
            return container
        } catch let fallbackError {
            fatalError("Could not create ModelContainer (fallback also failed): \(fallbackError)")
        }
    }
}
