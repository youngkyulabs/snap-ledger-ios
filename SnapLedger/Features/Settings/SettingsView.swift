import MessageUI
import SwiftData
import SwiftUI
import UIKit

/// Sub-screens that can be pushed programmatically from Settings.
enum SettingsRoute: Hashable {
    case fileSync
}

struct SettingsView: View {
    @Binding var path: [SettingsRoute]

    init(path: Binding<[SettingsRoute]> = .constant([])) {
        self._path = path
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Query private var settingsList: [AppSettings]
    @State private var showingPicker = false
    @State private var folderError: String?
    /// Stays false until the account is known, so the notice never flashes.
    @State private var isSyncOff = false
    @State private var showingMailComposer = false
    @State private var feedbackFallbackShown = false
    @State private var notificationPermissionDeniedAlert = false
    #if DEBUG
    @State private var sampleDataAlert: String?
    #endif

    private static let feedbackEmail = "youngkyulabs@gmail.com"

    /// Created at launch, so nil only if the store could not be prepared.
    private var settings: AppSettings? { settingsList.first }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                csvFolderSection
                if #available(iOS 27.0, *) {
                    automationSection
                }
                reminderSection
                fmAvailabilitySection
                Section {
                    NavigationLink {
                        CategoryEditorView()
                    } label: {
                        Label("카테고리", systemImage: "tag")
                    }
                }
                Section {
                    NavigationLink {
                        AdvancedSettingsView()
                    } label: {
                        Label("고급 설정", systemImage: "slider.horizontal.3")
                    }
                }
                #if DEBUG
                sampleDataSection
                #endif
                feedbackSection
                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("정보", systemImage: "info.circle")
                    }
                }
            }
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .fileSync: FileSyncView()
                }
            }
            .contentMargins(.bottom, 24, for: .scrollContent)
            .navigationTitle("설정")
            .messageAlert("저장 폴더", message: $folderError)
            .alert("메일 앱 열기 실패", isPresented: $feedbackFallbackShown) {
                Button("확인", role: .cancel) { }
            }
            .alert("알림 권한이 꺼져 있어요", isPresented: $notificationPermissionDeniedAlert) {
                Button("설정 열기") { openSystemSettingsURL() }
                Button("취소", role: .cancel) { }
            } message: {
                Text("알림을 받으려면 설정 → \(Bundle.main.displayName) → 알림에서 켜 주세요.")
            }
            #if DEBUG
            .alert("샘플 데이터", isPresented: $sampleDataAlert.isPresent()) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(sampleDataAlert ?? "")
            }
            #endif
        }
        // Changing the account means leaving the app, so each return checks again.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            isSyncOff = ICloudAccount.isSyncOff(await ICloudAccount.status())
        }
        .sheet(isPresented: $showingPicker) {
            FolderPicker(onPick: handlePickedFolder)
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showingMailComposer) {
            MailComposeSheet(
                to: Self.feedbackEmail,
                subject: FeedbackMail.subject,
                body: feedbackBody
            ) {
                showingMailComposer = false
            }
            .ignoresSafeArea()
        }
    }

    @available(iOS 27.0, *)
    private var automationSection: some View {
        Section {
            NavigationLink {
                AutomationGuideView()
            } label: {
                Label("알림으로 자동 추가", systemImage: "bell.badge")
            }
        } header: {
            Text("자동 추가")
        } footer: {
            Text("단축어 자동화로 카드·은행 앱 알림을 검토 목록에 넣어요.")
        }
    }

    private var csvFolderSection: some View {
        Section {
            if !hasFolder {
                Button {
                    showingPicker = true
                } label: {
                    Label("폴더 선택", systemImage: "folder.badge.plus")
                }
            } else {
                NavigationLink(value: SettingsRoute.fileSync) {
                    Label(currentFolderName() ?? "저장 폴더", systemImage: "folder.fill")
                }
            }
        } header: {
            Text("저장 폴더")
        } footer: {
            Text(isSyncOff
                ? "지금은 iCloud와 동기화되지 않아요. 설정에서 iCloud 로그인과 이 앱의 iCloud 사용을 확인해 주세요. 원하는 폴더에 월별 CSV로도 백업할 수 있어요."
                : "앱 데이터는 iCloud로 자동 동기화돼요. 원하는 폴더에 월별 CSV로도 백업할 수 있어요.")
        }
    }

    private var hasFolder: Bool {
        settings?.csvFolderBookmark != nil
    }

    private var reminderSection: some View {
        Section {
            Toggle("검토 알림", isOn: reminderEnabledBinding)
            if settings?.reminderEnabled == true {
                DatePicker(
                    "알림 시각",
                    selection: reminderTimeBinding,
                    displayedComponents: .hourAndMinute
                )
            }
        } footer: {
            if settings?.reminderEnabled == true {
                Text("매일 이 시각에 검토할 항목 알림을 보내요.")
            }
        }
    }

    private var reminderEnabledBinding: Binding<Bool> {
        Binding(
            get: { settings?.reminderEnabled ?? false },
            set: { newValue in
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                    settings?.reminderEnabled = newValue
                }
                try? modelContext.save()
                if newValue {
                    Task { await ensureNotificationPermission() }
                }
            }
        )
    }

    @MainActor
    private func ensureNotificationPermission() async {
        let scheduler = NotificationScheduler()
        let status = await scheduler.authorizationStatus()
        switch OnboardingPermissionAction.decide(status: status) {
        case .requestAuthorization:
            let granted = await scheduler.requestPermissionIfNeeded()
            if !granted {
                rollbackReminder()
            }
        case .openSystemSettings:
            rollbackReminder()
        case .keepOn:
            break
        }
    }

    private func rollbackReminder() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            settings?.reminderEnabled = false
        }
        try? modelContext.save()
        notificationPermissionDeniedAlert = true
    }

    private func openSystemSettingsURL() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: { settings?.reminderTime ?? .now },
            set: { newValue in
                settings?.reminderTime = newValue
                try? modelContext.save()
            }
        )
    }

    private var fmAvailabilitySection: some View {
        let status = AppleIntelligenceStatus.current
        return Section {
            HStack(spacing: 10) {
                Image(systemName: status.iconSystemName)
                    .foregroundStyle(status.iconColor)
                Text(status.shortLabel)
            }
            if status.offersSystemSettingsLink {
                Button {
                    openSystemSettingsURL()
                } label: {
                    Label("설정 열기", systemImage: "arrow.up.right.square")
                        .foregroundStyle(.primary)
                }
            }
        } header: {
            Text("자동 추출")
        } footer: {
            Text(status.detailMessage)
        }
    }

    private var feedbackSection: some View {
        Section {
            Button {
                openFeedbackMail()
            } label: {
                Label("피드백 보내기", systemImage: "envelope.fill")
                    .foregroundStyle(.primary)
            }
        } header: {
            Text("의견·문의")
        } footer: {
            Text("기능 요청·버그·일반 의견 모두 환영해요.")
        }
    }

    private func openFeedbackMail() {
        if MFMailComposeViewController.canSendMail() {
            showingMailComposer = true
        } else {
            feedbackFallbackShown = true
        }
    }

    private var feedbackBody: String {
        FeedbackMail.body(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            buildNumber: Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
            systemVersion: UIDevice.current.systemVersion,
            deviceModel: UIDevice.current.model
        )
    }

    private func currentFolderName() -> String? {
        guard let data = settings?.csvFolderBookmark else { return nil }
        return (try? BookmarkStore.resolve(data).url.lastPathComponent)
    }

    private func handlePickedFolder(_ url: URL) {
        guard let settings else { return }
        folderError = SyncCoordinator().changeFolder(to: url, settings: settings, in: modelContext)
    }

    #if DEBUG
    private var sampleDataSection: some View {
        Section {
            Button {
                Task { await seedSampleData() }
            } label: {
                Label("샘플 데이터 채우기", systemImage: "wand.and.stars")
            }
            Button(role: .destructive) {
                clearSampleData()
            } label: {
                Label("샘플 데이터 지우기", systemImage: "trash")
            }
        } header: {
            Text("개발자 · 스크린샷")
        } footer: {
            Text("디버그 전용. iCloud 로그아웃 상태에서만 채워집니다(오염 방지).")
        }
    }

    @MainActor
    private func seedSampleData() async {
        guard await SampleDataSeedGate.canSeedWithoutICloudPollution() else {
            sampleDataAlert = "iCloud에 로그인되어 있어 오염 방지를 위해 막았습니다. iCloud 로그아웃 후 다시 시도하세요."
            return
        }
        do {
            let counts = try SampleDataSeeder().seed(into: modelContext)
            sampleDataAlert = "채웠습니다 — 지출 \(counts.expenses)건, 정산 \(counts.reconciliationMonths)개월, 예산 \(counts.budgets)개, 검토 \(counts.reviewItems)건."
        } catch {
            sampleDataAlert = "실패: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func clearSampleData() {
        do {
            try SampleDataSeeder().clear(in: modelContext)
            sampleDataAlert = "샘플 데이터를 지웠습니다."
        } catch {
            sampleDataAlert = "실패: \(error.localizedDescription)"
        }
    }
    #endif
}

#Preview {
    SettingsView()
        .modelContainer(for: AppSettings.self, inMemory: true)
}
