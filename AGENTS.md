# AGENTS.md

This file guides future AI assistant sessions through the SnapLedger codebase. It compresses key conventions, architecture, and build workflows so a new session can become productive quickly.

## One-Line Project Summary

A Korean personal finance app built on iOS 26 and Apple Intelligence. Receives card payment notification screenshots, receipt photos, or shared payment-notification text via the share sheet → VisionKit OCR (images only) → structured extraction via Foundation Models → user review → saved to CloudKit-backed SwiftData (single source of truth). If the user designates a storage folder, exports one-way monthly CSVs (optional, for backup & AI analysis).

## Build / Test

```bash
# Lint (strict, fast pre-validation independent of build)
swiftlint --strict --config .swiftlint.yml

# Build (generic simulator, standard daily build — runs SwiftLint build phase in strict mode)
xcodebuild -project SnapLedger.xcodeproj -scheme SnapLedger \
  -destination 'generic/platform=iOS Simulator' build

# Unit tests (Swift Testing — @Test / #expect)
xcodebuild test -project SnapLedger.xcodeproj -scheme SnapLedger \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=latest' \
  -only-testing:SnapLedgerTests
```

SwiftLint should be pre-installed via `brew install swiftlint`. If not installed, the build phase prints a warning and gracefully passes (lint violations fail the build, but tool absence passes).

`SnapLedgerTests` runs serially (`parallelizable = "NO"` in the shared scheme). Every test is MainActor-isolated, so parallel runs only queue on the main thread: reported durations and `.timeLimit` then count that wait, which on CI pushed a 4 ms test past its 1-minute limit. Serial is also faster (whole suite about 3 s of test time, no simulator clone).

Simulator device names can be confirmed with `xcrun simctl list devices available | grep iPhone`. Defaults to `iPhone 18 Pro`. (Note: if multiple iOS runtimes are installed, you can specify `OS=26.5` or use the device ID from `xcrun simctl list devices`).

## CI / CD

Separation of concerns:

- **CI is GitHub Actions** (`.github/workflows/ci.yml`): Full suite of `swiftlint --strict` + `xcodebuild build` + `xcodebuild test` on every push and PR. All lint, build, and test gates are enforced here.
  - **Runner is `xcode-27`** (public preview), matching local and Xcode Cloud (Latest Release). Its iOS 27 simulators have no iPhone 17 Pro, so the test destination is `iPhone 18 Pro`. The pinned actionlint does not know the label, so `.github/actionlint.yaml` registers it; drop that file once an actionlint release lists `xcode-27`.
  - **`codeql-swift.yml` stays on `macos-26` with `xcode-version: '26'`** (Swift 6.3) because CodeQL supports Swift only up to 6.3. Move both to `xcode-27` / `latest-stable` once CodeQL supports Swift 6.4.
- **CD is Xcode Cloud**: Archive → TestFlight upload only. Automatically triggered on pushes to `main` when build-affecting code changes (path filtering in the Xcode Cloud workflow's start condition skips doc-only changes). Can also be triggered manually via App Store Connect web or Xcode's Cloud tab (**Start Build**). Build numbers are auto-incremented by Xcode Cloud (`CURRENT_PROJECT_VERSION` in pbxproj remains static).
- **Release is tag-triggered**: Pushing a `v*` tag starts two things in parallel. The Xcode Cloud `Tag Release` workflow archives and uploads to TestFlight; it deliberately has **no path filter**, because release tags sit on docs commits the main-push filter would skip (it was created through the App Store Connect API; the request body is in git history as `scripts/create_tag_workflow.py`). The GitHub Actions `Release` workflow (`.github/workflows/release.yml`) runs `preflight`, uploads metadata and screenshots via `fastlane deliver`, then waits for that build to reach `VALID` and links it to the App Store version. Once that link succeeds, the `github-release` job creates the GitHub Release with GitHub's generated notes (merged PRs since the previous GitHub Release, not the previous tag). **Review submission stays manual.** The `release` job refuses tags that are not on `main`.
- **`main` always carries the next version**: App Store Connect rejects any build whose version is not above the last approved one, so once a version ships, every main-push Xcode Cloud run still carrying it fails at "Preparing build for App Store Connect". Once the release job has run `deliver` (even if link-build fails afterwards), the `bump` job in `release.yml` opens `chore/bump-after-vX.Y`, raising `MARKETING_VERSION` to the next minor (`scripts/version_bump.py`; skipped when `main` is already ahead). The branch is named after the tag because a patch release computes the same next version as the minor before it. Merge the PR right after vX.Y is approved: until then main builds still upload as X.Y and a rejected binary can be rebuilt from main; after that, every build-affecting push fails until it lands. Edit the version on that branch first if the next release is a patch or major. The PR is opened with `GITHUB_TOKEN`, so its CI runs wait for **Approve workflows to run** on the PR. Opening it needs **Allow GitHub Actions to create and approve pull requests** enabled in the organization's Actions settings and then the repository's (the organization setting gates the repository one).
- **App Store metadata lives in `fastlane/metadata/ko/`**: All seven localized fields deliver uploads are tracked, because deliver silently skips fields whose files are absent. `preflight` blocks on a missing file, an over-limit field, a `release_notes.txt` identical to the previous version's published What's New, or an open draft for another version (which deliver would rename). App-level fields not tracked here (copyright, categories, age rating, review information) are set in App Store Connect; the rationale for all values is in `internal/app-store-submission.md`. Screenshots are captured, not hand-made: `scripts/capture_screenshots.sh` runs the `AppStoreScreenshotTests` UI test on four simulators (sets `iphone69`, `iphone63`, `iphoneduo`, `ipad13`), launching the debug app with `-SeedSampleData` (sample data seeded behind the same iCloud gate, onboarding skipped), and writes `internal/screenshot/<set>/NN-<cut>.png` after checking the count and pixel size; capture rules are in `internal/sample-data/README.md`. `fastlane/screenshots/` is generated from those folders by `scripts/stage_screenshots.sh` and is gitignored; deliver picks each display type from pixel size, and iPhone Duo (`APP_IPHONE_DUO`) needs fastlane 2.241.1 or later. The iOS 27 product page header and search results images (`internal/creative/header-16x9.png` and `search-16x9.png`, rendered from `header.html` and `search.html` by `scripts/render_creative.sh`) are not handled by deliver; they are added by hand in App Store Connect after the release job, per `internal/app-store-submission.md` §5. Both commands need `ASC_KEY_PATH` (the `.p8`, kept under `~/.appstoreconnect/private_keys/`), `ASC_KEY_ID` and `ASC_ISSUER_ID`; CI gets them from repository secrets plus the `XCODE_CLOUD_TAG_WORKFLOW_ID` variable.
  - `python3 -m scripts.asc_release audit` — compare the repo against App Store Connect.
  - `python3 -m scripts.asc_release preflight --tag vX.Y --workflow-id $ID` — the release gate, without uploading anything.

**SwiftLint build phase is skipped on Xcode Cloud**: The first line of the build phase detects `CI_XCODE_CLOUD=TRUE` and early-exits. This is because (1) the lint gate is already enforced by GitHub Actions, and (2) it avoids the overhead and warnings of running `brew install swiftlint` on every Xcode Cloud worker. It continues to run strictly in local builds and GitHub Actions.

## Module Layout

Folder names dictate roles. Refer to this table when deciding where code belongs:

| Directory | What belongs here | What does NOT belong here |
|---|---|---|
| `App/` | App entry point, shell, App Group constants | Business logic, domain models |
| `Models/` | SwiftData `@Model` (6 expense models + 7 budget/reconciliation models) | Non-SwiftData DTOs (those belong in `Services/`) |
| `Services/` | Business logic (OCR, extraction, save orchestration, domain helpers) | UI, file/system IO |
| `Storage/` | File, clipboard, and bookmark IO | Business decisions (what data to save belongs in `Services/`) |
| `Features/` | UI tab views + onboarding (SwiftUI) | System integrations (BGTask/Intent/Notification) → `System/` |
| `System/` | System integration points (BGTask, AppIntent, UNUserNotification) | SwiftUI views |

```
SnapLedger/                          # Main app target (synchronized root group)
  App/                               # App entry point
    SnapLedgerApp.swift              # @main, ModelContainer (groupContainer), BGTask register
                                     #            + prepareLocalStore: creates the AppSettings row (views only read it) and deletes dismissed review entries at launch
    ContentView.swift                # TabView shell (Review/History/Ledger/Settings) + scenePhase observer + onboarding gate
                                     #            + Return to current month on Ledger tab reselection (resetNonce)
    AppGroup.swift                   # group.com.youngkyu.snapledger container / inbox URL
    SeededLaunchView.swift           # DEBUG: with -SeedSampleData, seeds sample data and skips onboarding before showing ContentView (screenshot capture)
  Info.plist                         # Partial plist: BGTaskSchedulerPermittedIdentifiers + UIBackgroundModes
                                     #            + ITSAppUsesNonExemptEncryption
  SnapLedger.entitlements            # App Group
  AppIcon.icon / Assets.xcassets

  Models/                            # SwiftData @Model
    AppSettings.swift, ParsedEntry.swift, SavedEntry.swift, PendingImage.swift, MerchantCategory.swift, CategoryPreset.swift
    AppSchema.swift                  # ModelContainer schema definition — separates cloudModels (CloudKit private DB source of truth) / localModels (App Group, intent sharing). Register new @Model here only
    # --- Budget & Reconciliation (Budget tab) ---
    CategoryBudget.swift             # Per-category monthly limit (auto-carries forward from effectiveFrom, monthlyLimit=0 is cancellation tombstone)
    MonthlyReconciliation.swift      # Monthly reconciliation header (monthKey + note). Amount items are split into separate models below
    IncomeItem.swift                 # Monthly income item (name + amount, sortOrder)
    CardUsageItem.swift              # Monthly card usage item (name + this month's amount + previousAmount = prior bill paid this month)
    SavingsItem.swift                # Monthly savings item (name + amount)
    AccountMonthlyBalance.swift      # Per-account starting/ending balance + interest
    CashAdjustment.swift             # Cash flow adjustments (inflow/outflow, name + amount + note) — co-located with CashAdjustmentDirection enum

  Services/                          # Business logic (fully unit-testable)
    OCRService.swift                 # protocol + VisionKitOCRService (Korean/English accurate)
    ResumeOnce.swift                 # Resumes a checked continuation at most once (Vision can report one failure twice)
    PaymentText.swift                # What payment text looks like, shared by the two below: card issuer names (prefix list + exact short names: 삼성, LOTTE, 신한 SOL페이…),
                                     #            approval words, and the lines that show an amount
    CandidateHeuristics.swift        # Payment signal scoring on OCR text (blocks hallucinations on scenery photos)
                                     #            + merchant/amount candidates: names after a date or time first, each payment's merchant from its own amount line
    ExtractionService.swift          # protocol + FoundationModelsExtractionService (dynamic prompt, multi-transaction)
                                     #            + fits the source text to the model (token budget, head + tail lines) and drops item breakdowns that may be partial
    PaymentExtraction.swift          # @Generable PaymentExtraction(transactions:[Transaction])
    ExtractionRules.swift            # normalize: corrects the model's answer against the source text (dates and years, pay provider names, cleared issuer names); pure
    ExtractionRules+Cleanup.swift    # Placeholder items, bookkeeping-line items, lone items restating the payment, duplicate rows, partial breakdowns
                                     #            + cardholder name / card product on the greeting line ("김민준 님, 현대 Z work 승인")
    ExtractionRules+SourceDate.swift # Date the model left empty, read from the text next to that payment's amount (or the text's only date)
    ExtractionService+Retry.swift    # One retry when every transaction echoes the prompt's placeholder merchant
    BankNoticeRules.swift            # Bank deposit/withdrawal notices: is this text one, does it hold no new spending, its amount and date (pure)
    ExtractionService+BankNotice.swift # Shared-text entry point: bank notices get a short prompt of their own, other text the usual path
    AppleIntelligenceStatus.swift    # FM availability → user-friendly copy (shared entry point for Settings/Onboarding/Review)
    PendingProcessor.swift           # @MainActor pipeline: reconcile inbox → OCR (images) / read text (.txt) → heuristic → extract → ParsedEntry
                                     #            + DrainState (shared per process): drain serialization, rerun-on-request, in-flight set that requeue skips
                                     #            + deletes a row flagged discardsWhenNothingFound (intent text) with its file when nothing is extracted
                                     #            + requeueFailedOnce: a failed extraction runs again once, when the Review tab next becomes active (PendingImage.autoRetried)
    SaveCoordinator.swift            # Confirm review → SavedEntry creation + CSV export + category learning
                                     #            + a failed save undoes only its own changes (the review editor edits entries in place)
    CategoryLearner.swift            # Merchant → category learning & lookup (a receipt item is looked up as "<merchant> - <item>" first, then by merchant)
    CategoryPresetStore.swift        # Preset CRUD on the cloud records + the AppSettings.categoryPresets cache; lists a name once when devices seeded it separately
    CategoryValidation.swift         # Determines if a category is off-list (warning only, pure)
    ImageImporter.swift              # Normalize imports from + menu (photos, clipboard, files, drop) → inbox
    InboxPayload.swift               # Classifies an inbox file as image or shared text (.txt) + reads text + trims/caps text at 2,000 chars (pure)
    CandidateAutoFill.swift          # Auto-fill category/amount by merchant on new review entry (pure)
    EntryReorder.swift               # Drag-and-drop item reordering → sortOrder recalculation (pure, shared with reconciliation items)
    EntrySaveValidation.swift        # Required field validation before saving review entry (pure; a 0 amount saves only when typed)
    ReviewQueue.swift                # Review count = entries in review + failed items (title, tab badge, icon badge, reminder all use it)
    ReviewAmountInput.swift          # Review amount field ↔ ParsedEntry (amount + amountEntered), so a typed 0 differs from an empty field
    ReviewDateStatus.swift           # Flags dates outside normal range (today/yesterday) → tooOld/future warnings (pure, relative to entry.createdAt)
    ReconciledMonthWarning.swift     # Warns before adding an entry to a closed month whose reconciliation balanced (pure) + ReconciledMonthGuard (fetches that month's reconciliation rows and saved entries at save time)
    SyncCoordinator.swift            # CSV one-way export orchestration (expenses + reconciliation + budget) + folder reachability check (isFolderReachable)
                                     #            + changeFolder: registers a picked folder, backfills it, and returns the message for either failure
    SyncCoordinator+Files.swift      # ExportMonths + staleExportNames (pure: which monthly files Export All may prune)
    SyncCoordinator+Reconciliation.swift # Reconciliation CSV export & monthKeys (domain → ReconciliationCSV)
    SyncCoordinator+Budget.swift     # Budget CSV export & month range calculation (flattens carryover via resolveAll → BudgetCSV)
    CSVFolderAccess.swift            # Storage folder bookmark resolution + reachability check + exportBestEffort (logs a failed export instead of failing the save)
    ICloudAccount.swift              # Container id + account status; isSyncOff counts only a missing or restricted account, so a temporary state raises no false alarm
    MonthKey.swift                   # Month arithmetic on the integer key (YYYYMM) + its "2026-05" file text and "2026년 5월" label (pure)
    Int+ZeroPadded.swift             # Zero-padded digits without format strings
    CloudStoreMigration.swift        # Copies rows of the pre-CloudKit store into the cloud store (snapshot → upsert by id)
    CloudStoreMigration+Launch.swift # Launch steps: read the unmigrated store before the container opens, then migrate each group in one save
    SampleData/                      # DEBUG: sample data for screenshots — fixtures, CSV parsing, seeder, iCloud gate, launch argument
    CategoryBudgetStore.swift        # Category limit CRUD + effectiveLimit carryover calculation + applyLimitEdit (past month = that month only)
    ReconciliationDraft.swift        # Editable month state (ReconciliationDraft + item drafts carrying the stored row's id) + upsert by id
    ReconciliationRow.swift          # Row ↔ draft mapping of the 5 item models + current(for:) = the month's rows, one per item id
    ReconciliationStore.swift        # Monthly reconciliation draft load/save/delete, carry-forward, CSV row generation
                                     #            + loadDraft throws on a failed read, and the view then blocks editing (a save compares against what was read)
                                     #            + saveEdits: the screen loads a month once, so it saves only what changed since then on top of the rows stored now (a synced change to another item stays)
    ReconciliationSummary.swift      # Reconciliation summary calculation (actual spending / recorded spending / discrepancy, isReconciled status) — pure

  Storage/                           # File, clipboard, and bookmark IO
    CSVWriter.swift                  # Monthly expense CSV (expenses-YYYY-MM.csv) writer
    CSVField.swift                   # Field quoting (RFC 4180)
    CSVParser.swift                  # Parser for History tab monthly CSV viewer
    BookmarkStore.swift              # Security-scoped bookmark creation & resolution
    FolderBookmarkHelper.swift       # BookmarkStore wrapper — applies URL → AppSettings.csvFolderBookmark
    ClipboardImport.swift            # Reads the pasteboard for + menu paste: images, else text (trimmed, capped) as .txt
    ClipboardExporter.swift          # CSV table rows → TSV (+HTML) payload (for pasting into Numbers)
    ReconciliationCSV.swift          # Monthly reconciliation CSV (reconciliations-YYYY-MM.csv) writer/parser — AI-friendly export
    BudgetCSV.swift                  # Monthly budget CSV (budgets-YYYY-MM.csv) writer (category, limit) — AI-friendly export
    ExportFolderFiles.swift          # Lists the storage folder; writes a CSV (BOM + header + lines, or deletes the file when there are no lines) and deletes a file under coordination

  Features/                          # UI views
    MonthNavigationRow.swift         # ◀ Current Month (menu) ▶ month selection row (owned by LedgerTabView)
    ChipRow.swift                    # Horizontal selectable chips that keep the selection in view (presets, merchant/amount candidates) + OffPresetWarning — shared by both entry editors
    KeyboardDismissButton.swift      # Button above the keyboard that ends editing
    MessageAlert.swift               # .messageAlert(title, message:) and Binding.isPresent() for alerts driven by an optional
    AppleIntelligenceStatus+Color.swift # Status icon tint
    Bundle+DisplayName.swift         # App name shown in settings instructions
    EntryRowLabels.swift             # CategoryChip (category capsule) + NotePreview (memo glyph + one-line note) — shared by review & history rows
    Review/                          # ReviewListView (+ menu, drop zone, badge, processing indicator), EntryEditorView (chip row + ReviewDateStatus date warning icon),
                                     #            BudgetToastView (bottom floating toast on budget threshold during review save), FailedImagesSection, InboxImage
    History/                         # HistoryView (@Query SavedEntry, daily sections + .searchable; toolbar calendar icon → HistoryCalendarView), SavedEntryEditorView,
                                     # HistoryCalendarView (month calendar of daily totals, selected day's entries below, reorderable within the day; selection survives month changes) + HistoryCalendarGrid (fixed 6×7 grid, Sunday first),
                                     # HistoryCalendar (pure: cells, daily totals, day state, initial selection, month range),
                                     # CSVFileView (monthly table viewer + multi-select copy/share), HistoryGrouping, EntrySearch (pure — partial match for merchant/category/note + exact match for amount)
    Statistics/                      # StatisticsSections (ledger list sections: 카테고리 비중 donut + 월별 추세),
                                     # CategoryTotalsSheet (donut tap → 카테고리별 합계), CategoryEntriesView (category drill-down, pushed inside a sheet's stack),
                                     # StatisticsAggregation (pure), CategoryColor (pure)
    Budget/                          # LedgerTabView (tab shell: NavigationStack + single ledger List whose first section is the month selector; owns BudgetRoute destinations and the drill-down sheets;
                                     #            a month with no saved entries and no reconciliation row shows only a "기록 없음" notice),
                                     # BudgetSections (ledger list sections: 정산하기 + 전체 진행률), CategoryProgressSheet (전체 진행률 tap → 카테고리별 진행률 + 한도 없는 지출),
                                     # BudgetLimitEditView (per-category limit entry saved when a field's editing ends; the month's total budget in the navigation subtitle), BudgetProgress (pure: usage vs. limit), BudgetProgressLabels (shared progress colors/labels + BudgetLineRow),
                                     # MonthlyReconciliationView (inputs for income/cards/savings/balances/cash flow),
                                     # ReconciliationEditors (account/item/card editor rows), ReconciliationVerdict+Color (status/discrepancy colors)
    Settings/                        # SettingsView (storage folder row = folder name → storage folder view / reminder / FM status),
                                     # AdvancedSettingsView (categories / extraction guide), CategoryEditorView (preset add/delete/reorder),
                                     # AutomationGuideView (iOS 27+: steps for a Shortcuts notification automation running the text intent),
                                     # AboutView, FolderPicker, FeedbackMail (pure), MailComposeSheet
    Sync/                            # FileSyncView (storage folder view = Export All + Change Folder)
    Onboarding/                      # OnboardingView + ValuePage/SetupPage + AppearStep/PermissionAction (pure)

  System/                            # System integrations (not views)
    Background/BackgroundRefresh.swift          # BGAppRefreshTask
    Intents/AddExpenseFromImageIntent.swift     # AppIntent (Spotlight/Siri): image → InboxIntentRunner
    Intents/AddExpenseFromTextIntent.swift      # AppIntent for payment text (Shortcuts automations) + IntentTextInput (pure: trim, 2,000 cap, payment-signal gate)
    Intents/InboxIntentRunner.swift             # Writes the inbox file + row, starts a drain, waits up to 20 s for that file → InboxIntentOutcome (dialog copy), then updates the badge and reminder
    Intents/SnapLedgerShortcuts.swift           # AppShortcutsProvider
    Notifications/NotificationScheduler.swift   # UNUserNotification wrapper
    Notifications/ReminderContent.swift         # pure: time/count → body & single-fire trigger
    Notifications/ReminderRefresher.swift       # Reschedules/clears notifications from settings & review count (ContentView, BGTask, intents)

SnapLedgerShareExtension/            # Share Extension target (synchronized root group, separate)
  ShareViewController.swift          # Silent UIVC, copies NSItemProvider images and shared plain text (as UUID.txt) to App Group inbox
  Info.plist                         # Explicit plist: NSExtensionPrincipalClass, image + text activation
  SnapLedgerShareExtension.entitlements   # App Group

SnapLedgerTests/                     # Swift Testing — mirrors source structure
  Models/    Services/    Storage/    Features/    System/

SnapLedgerUITests/                   # XCTest UI tests
  AppStoreScreenshotTests.swift      # App Store screenshot cuts; skipped unless run by scripts/capture_screenshots.sh
```

## Key Architectural Decisions

1. **Share Sheet → Inbox File → Main App Reconcile**
   The Share Extension does not create `PendingImage` rows directly. It only writes files to `App Group container/inbox/` and dismisses. The main app reconciles the inbox on launch, foreground transition, or BGTask execution via `PendingProcessor.reconcileInbox`, creating `PendingImage` rows for any unmapped files. This design avoids sharing `.swift` files across target memberships under Xcode 16 `PBXFileSystemSynchronizedRootGroup` — the extension only needs an inline App Group identifier constant without depending on SwiftData.
   - **Images and Text Share the Same Inbox**: The extension accepts images (`NSExtensionActivationSupportsImageWithMaxCount`) and plain text (`NSExtensionActivationSupportsText`; the dictionary keys are OR'd, so the extension appears in both share sheets). Shared text is written as `UUID.txt` (trimmed, capped at 2,000 characters by `ShareViewController.maxTextLength` — `InboxPayload.maxTextLength` on the app side, since the targets share no code — to keep whole articles out of the inbox; fitting the model is the extraction service's job, see Decision 4). An item's text is used only when none of its images reached the inbox, so a post with a screenshot plus a caption stays one entry; `attributedContentText` is the last fallback for apps that attach no provider. The + menu's paste follows the same rule (`ClipboardImport`): pasteboard images first, else its text as `UUID.txt`; a read the paste prompt denied reports that instead of an empty clipboard. `InboxPayload.isText` routes `.txt` files past OCR straight into the payment-signal gate; everything after that is the same pipeline, so the only text-specific piece is the review preview (`InboxTextView` instead of the image). A failed row that held no payment sets `PendingImage.foundNoPayment`, which hides "다시 시도"; the message strings kept in `PendingImage` only recognize rows failed by versions up to 1.6.

2. **Guard Foundation Models**
   Always check `FoundationModelsExtractionService.isAvailable`. If unavailable, processing drains are skipped entirely (`ContentView.drainPending`, `BackgroundRefresh.handle`), and the intents (`InboxIntentRunner`) report "Added to queue" instead. Note that Apple Intelligence may be unavailable in simulators, requiring on-device testing.

3. **All SwiftData Containers Use Group Container**
   `ModelConfiguration(schema: schema, groupContainer: .identifier(AppGroup.identifier))`. Intents run in the app process and receive the app's own container through `AppDependencyManager` (`SnapLedgerApp.provideToIntents` → `@Dependency var modelContainer`), cloud store included, so learned categories reach them. They work in a fresh `ModelContext`, so their saves carry only their own changes, never a review edit in progress on `mainContext`.

4. **Extraction Accuracy via Prompt + User Guide**
   `FoundationModelsExtractionService.instructions(today:customGuide:categories:)` is the single source of truth. Explicitly defines payment notification patterns (`<amount>원 일시불`) and forbidden secondary amounts (`누적`, `잔액`, `한도`, `포인트`, etc.). `@Guide` delegates to instructions (no hardcoding). When users specify custom guides in Settings, they are appended to the end of the prompt under "User Guide (takes precedence over rules above)".
   - **Source Text Is Fitted to the Context Window (`extract`)**: Korean text measures about one token per character, the prompt (instructions + schema) takes about 1,900 tokens before any custom guide, and the response grows with the input — so a 2,000-character receipt overflowed a 4,096-token window. `extract` measures the prompt with `tokenCount` (iOS 26.4+; a fixed 1,000 characters before that) and leaves `responseTokenReserve` for the answer, which `.maximumCount` on `transactions` and `items` keeps bounded and stops runaway item lists. Over-long text keeps whole lines from its head and tail, since receipts put the total last. Every item becomes its own entry, so when the source was cut or `items` hit its cap the breakdown is dropped and the receipt saves as one entry at its total (`dropPartialItems`). The gate and candidate pools in `PendingProcessor` still see the full text.
   - **Year Resolution Depends on Whether the Source Text States One (`normalize`)**: `hasExplicitYear` requires a date separator (`2026-09-13`, `2026년`) so amounts, times, and card numbers are not read as years. When the text states no year the model's year carries no information and is discarded — `snapYearToNearest` rebuilds the date from month/day on today's year, stepping back one year only if that lands more than 2 days in the future (timezone slack). When the text does state a year it may legitimately be old (a scanned receipt), so `normalizeYear`'s ±1 year correction applies instead. Snapping replaced a single-step correction that left dates two or more years off uncorrected.
   - **Item Breakdowns and Duplicate Rows Are Cleaned (`normalize`)**: Every item becomes its own `"<merchant> - <item>"` entry, and the model (measured on macOS 27) answers notifications with the prompt's placeholder item or with the payment itself as one item. A placeholder item clears the whole breakdown but keeps the transaction (`droppingExampleItems`); only a placeholder merchant drops it. An item named after a bookkeeping line (인센티브, 잔액, 누적, 적립, 포인트, 캐시백, 마일리지, 한도) is dropped when the payment stands without it — nothing else is listed and no such item carries the payment's amount, or the other items add up to it — so a local-currency notification's incentive line no longer replaces the payment while a receipt product such as "포인트 니트" stays (`droppingNonSpendingItems`, before folding, which would otherwise move an incentive into the amount). A lone item is folded into its transaction when its name matches the merchant (ignoring case and spacing, or with extra trailing words such as a branch name), or when it names a merchant-less transaction whose amount it repeats; folding keeps the item's amount, which is what the entry saved before (`foldingRestatedItem`). A lone item with a distinct name stays when its name is printed in the source text, because it is sometimes the real merchant (the model can take a card product name such as `삼성법인` as the merchant); it is folded when it repeats the payment's amount under a made-up name — only status words (결제, 완료, 승인, 일시불, 할부), or a word the source text does not hold, such as "카페 음료" on a card approval (`isMadeUpItemName`; the name is looked up whole and then word by word, ignoring spacing). A status label is never moved up into an empty merchant. After card issuer names are cleared, a bare row (no merchant, no items) repeating a named row's amount on its date or with no date of its own (a receipt's approval line, which comes back undated) and an empty row beside rows with data are dropped (`droppingRedundantTransactions`); a row with items is never dropped, since each item is an entry.
   - **Merchants on Mixed Screens Come From the Payment's Own Line (`CandidateHeuristics`, `PaymentText.isCardIssuerName`)**: A payment banner over a home screen, web page or chat often comes back with the issuer or card-app title as the merchant ("현대카드", "삼성", "LOTTE"). `normalize` clears issuer names — the prefix list plus exact short names, exact so "삼성서울병원" survives — and `CandidateAutoFill` refills the merchant from that transaction's candidates. Lines holding a date or time are not discarded: the name after the last date/time ("10/10 12:41 찌개애감동") is taken and ranked before plain lines, so time-only lines such as status-bar clocks no longer fill the merchant. A time token includes seconds and AM/PM, a weekday right after a date ("10/09(금)") is dropped from the name, and a candidate needs at least one letter (a widget's "16°" never qualifies). Each transaction first looks next to its own amount (that line's easy-pay layout `<amount>원 · <name>` / `<name>에서 <amount>원`, or a date/time line within the next two lines; on a card approval's amount line (승인/일시불/할부), a date/time that names nothing takes the line between it and the amount, else the line below it, skipping clocks and "1분 전"; elsewhere a list's next entry sits there), so two banners do not share one merchant. In text with a card approval word, the cardholder's name before "님" (masked or not, but not "님에게"/"님이", which name a transfer's other party) and the card product between "님," and "승인" are cleared like issuer names (`isCardholderGreeting`); measured on macOS 27, Hyundai's "<name> 님, 현대 Z work 승인 / <amount>원 일시불, M/D HH:mm / 네이버페이" came back with the name or the product as the merchant in all 28 runs, since the prompt calls pay providers non-merchants. A greeting line without "님" ("현대 Z work 승인" alone) still keeps the product. A prompt sentence listing non-spending amounts was measured and dropped: it lifted banner screens but made the model answer the issuer on KakaoTalk card-channel approvals.
   - **An Empty or Unprinted Date Is Read From the Source Text (`sourceDate`)**: The model sometimes leaves `date` empty although the text prints one (measured on macOS 27: 13/13 runs on three inputs such as `11.24` on the amount line or `11/15` on the line below it; the cause is not isolated, since the same date in another layout came back), and `PendingProcessor` then saves today, which hides the error for same-day notifications and breaks past ones. `normalize` fills such a date from the amount's line or the two below it (only the amount's line when several payments came back, and none when the amount's lines disagree), else from the text's only date, before the year step. Dates count as `2026-11-24`, `11월 24일`, or a bare `11/24`/`11.24` followed by a time or weekday (or `11/24` ending its line) — the model leaves dateless text empty, so a looser pattern turned ratings, weights, percentages and addresses ("★4.9", "1.5 kg", "연 4.5%", "역삼동 12-3") into past dates. A date the model gave is replaced only when the text prints its month and day nowhere, in any form (`monthDayIsWritten`: M/D, M.D, M-D, M월 D일), a date sits next to that payment's amount (`anchoredOnly`, never the text's only date, so a dateless "지금" banner does not take a news article's date; lines below stop at another payment's amount, so a stacked banner keeps its own), and that date, after the year step, falls within the 90 days up to today (`resolvedDate`; a payment is not in the future, so a screening, arrival or due date beside the amount — "12/24(목) 19:30", "12/04(금) 도착", "할부 2/3" — leaves the model's today in place instead of becoming last year's date): measured on macOS 27 (2026-12-20), the model answered the prompt's today instead of the printed date in 15 of 17 runs on four card approvals dated before today, and October's recorded holdout3 answers show the same (dates 48/68 → 55/68 on replay, nothing else changed; `results/2026-12-20-model-date-today.txt`).
   - **Extracted Dates Are Stored at Local Noon (`ExtractionRules.parseDate`)**: months and days are read back with `Calendar.current`, so UTC midnight landed on the previous day west of UTC.
   - **Placeholder Echo Retry (`retryingOnExampleLeak`)**: When every transaction copies the prompt's placeholder merchant, `extract` asks once more in a new session; the second answer stands either way.
   - **Measure Before Changing Extraction**: `internal/extraction-probe/` (see its README) runs the app's extraction path on this Mac's model (macOS 27; the simulator cannot run it) against synthetic corpora and held-out sets with adoption gates fixed before measuring.

5. **Dynamic Category List**
   `AppSettings.categoryPresets` (user-editable) is injected directly into the prompt. The model is soft-constrained to pick from this list.

6. **CSV Writes Protected by NSFileCoordinator**
   All three writers go through `ExportFolderFiles.replaceCSV`, which rewrites the month's whole file (BOM, header, rows) under `.forReplacing`, or deletes it when the month has no rows. Months are integer keys (`MonthKey`, YYYYMM) everywhere; only the file name spells them `YYYY-MM`.

7. **CSV is a One-Way Export Backup (`SyncCoordinator`) — CloudKit as Source of Truth (Phases 1–4)**
   CloudKit-backed SwiftData is the sole source of truth for all persistent data. CSVs are **export-only backups across 3 kinds (expenses, reconciliation, budget)**, not a source of truth. Consequently, file-to-app import, external modification detection, conflict resolution UI, `CSVFileState` fingerprints, and `FileFingerprint` have all been removed.
   - **Export (App → File)**: Save, edit, delete, and reorder operations trigger a **best-effort** rewrite of the affected month's CSV. If no folder is configured or writing fails, the commit remains successful — `CSVFolderAccess.exportBestEffort`, called by `SaveCoordinator` (expenses + that month's budget), `ReconciliationStore` (reconciliation + that month's budget) and `CategoryBudgetStore` (budget edits). CSV export is completely optional, so data remains secure in CloudKit even without a configured folder.
   - **Entry Point**: **Settings → Storage Folder row** → `FileSyncView` ("Storage Folder"). Offers **Export All** (`SyncCoordinator.exportAll`, backfilling all app months for expenses, reconciliations, and budgets into the folder) and **Change Folder**. Export All first lists `expenses|reconciliations|budgets-YYYY-MM.csv` files whose month has no data (`staleExports`); when there are any, a confirmation dialog offers to delete them (`pruneStale: true`) or to export only. A kind with no data at all is never pruned (`staleExportNames`), because a store that has not synced yet looks empty; months of a partly synced kind can still be listed, which the dialog warns about. Selecting a new folder backfills **without** pruning. Every fetch on the export path throws on failure (never `(try? fetch) ?? []`), because the writers delete a month's file when given no rows.
   - **Deleted / Moved Folder Handling**: Even if a security-scoped bookmark resolves, the physical directory may no longer exist → verified via `SyncCoordinator.isFolderReachable` (`BookmarkStore.isReachableDirectory`). `FileSyncView` presents a "Folder not found + Change Folder" banner. Export routines quietly skip missing/unreachable folders (best-effort).

8. **Category Budgets Auto-Carry Forward via `effectiveFrom` (`CategoryBudget` / `CategoryBudgetStore`)**
   Budgets do not create rows for every month. `CategoryBudget(category, monthlyLimit, effectiveFrom)` automatically repeats each month from `effectiveFrom` until the next change. The effective limit for a month is the latest row where `effectiveFrom <= month` (`CategoryBudgetStore.resolveLimit`). Clearing a limit is represented by a `monthlyLimit = 0` tombstone starting in that month (preserving historical limits). Two devices that set one month before syncing leave two rows for it: the latest `updatedAt` wins on every device, and an edit writes every copy and deletes none. The next-month row that a past-month edit adds is dated 1970, so it never beats a limit someone typed. The Budget tab restricts navigation to months up to the current month because future months are not locked.
   - **Budget CSV is a Monthly Effective Limit Snapshot (`budgets-YYYY-MM.csv`)**: Header `카테고리,한도`, UTF-8 with BOM. `CategoryBudgetStore.resolveAll` flattens carryover at export time and writes only categories with an effective limit > 0 in preset order (off-list items alphabetical at the end). One-way best-effort export (piggybacking on expense/reconciliation saves and budget edits; `SyncCoordinator.exportAll` backfills `[earliest effectiveFrom ... current month]`, extended to the latest entry's month because saving a future-dated entry writes that month's file). Does not store actual spending or usage percentages — AI calculates those by joining with `expenses-*.csv`. If a month has no active limits, no file is written and any existing file is deleted.

9. **Monthly Reconciliation Splits Header + Item Models, Round-Trips to CSV (`MonthlyReconciliation` + 5 item models / `ReconciliationStore` / `ReconciliationCSV`)**
   A monthly reconciliation uses `MonthlyReconciliation` (monthKey + monthly note) as the header, with amounts split into `IncomeItem`, `CardUsageItem`, `SavingsItem`, `AccountMonthlyBalance`, and `CashAdjustment`. On entering the view, `ReconciliationStore.carryForwardDraft` prefills stable values from the prior month (account names & baseline balance, income/savings names + amounts; adjustments prefill names with 0 amounts; cards prefill this month's amount with 0 and `previousAmount` with last month's usage, since that bill is withdrawn this month).
   - **Items Keep Their `id` Across Saves and Months**: CloudKit merges edits per record, so a save updates the row of every item that stays instead of deleting and reinserting the month, and a carried-over item keeps last month's `id`. Two devices that fill in one month before syncing still store two rows, but with the same `(monthKey, id)`; `current(for:)` reads them as one. A save never deletes a copy of an item that stays (each device would delete the other's and leave none); it writes an edited item to every copy, and changes only `sortOrder` for a moved one, so an untouched row does not look newer than an amount entered elsewhere. The winner must be the same on every device: the latest `updatedAt` (`markPrefilled` dates untouched prefill to 1970), and for `AccountMonthlyBalance` and `CashAdjustment`, which store no edit time, entered values over prefill and then the larger value. Read rows for a sum only through `current(for:)`. A new `updatedAt` on those two would need a CloudKit production schema deployment.
   - **Summary and Verdict Centralized in `ReconciliationSummary` (pure)**: Calculates `actualSpending`, `recordedSpending`, difference, and `isReconciled(status:)` in one place so the Budget tab and reconciliation view reach identical conclusions. An in-progress month is considered "in progress" only after the user enters actual numbers (closing balance != opening balance, or this month's card usage); prior to that, `actualSpending` is gated to 0 to prevent prefill noise. `previousAmount` is deliberately excluded from that test because carry-forward prefills it. Closed past months are finalized if saved data exists.
   - **Reconciliation CSV is AI-Friendly + Lossless Round-Trip (`reconciliations-YYYY-MM.csv`)**: 6 columns `종류,항목,계좌,방향,금액,메모`, UTF-8 with BOM, RFC 4180 escaping. Designed to be self-describing in Korean since the primary consumer is AI — no date column (all reconciliation models are month-scoped), account balances unfold into opening/closing/interest rows, a card's prior bill unfolds into its own `전월카드대금` row merged back by card name on import, and monthly note is preserved with type `월메모`. One-way export-only (`SyncCoordinator+Reconciliation.exportReconciliationMonths`, best-effort), identical to expense CSV.

10. **History Calendar Animations Inside a List (`HistoryCalendarView`)**
   The month slide is a `.push` transition on the grid inside a `List` row, and `List` drops it in three cases measured on the simulator: a non-animated change landing in the same update as the animated one (so the direction is set first and the month changes on the next main-actor tick), rows in another section or a toolbar item being inserted or removed while it slides (so the selected day is kept across months and the CSV button is disabled rather than hidden), and a grid that re-measures (so it is a fixed 6×7 with fixed-height cells). To check motion, set the animation to `.linear(duration: 8)` and screenshot right after tapping; screenshots land 2–3 s late.

11. **Intents Queue Through the Drain (`InboxIntentRunner`)**
   Automations can fire several intents at once, so an intent writes its file and row, starts a drain in an unstructured `Task` (no intent's time limit can cut off a file another intent queued), and polls its own row by filename in fresh contexts for up to 20 s, under the system's 30 s intent limit. `DrainState` keeps extraction to one model session at a time; a file still waiting at the deadline reports "queued" and the app finishes it. The text intent queues only text with a payment signal (`IntentTextInput`) and flags its rows `discardsWhenNothingFound`: text that passes the loose gate (a comma number, "결제") yet yields no payment is deleted with its file, and the dialog reports the skip. A thrown extraction stays a retryable failed row, and image rows keep their failed row for manual entry. Cross-channel duplicates (SMS, push, Wallet) and cancellation or billing notices reach review like any other entry.

12. **Bank Notices Take Their Own Path, From Text Only (`extractSharedText`, `BankNoticeRules`)**
   The card prompt reads every deposit, card bill and savings transfer as spending, so `PendingProcessor` hands `.txt` files to `extractSharedText`, which routes text that reads as one bank notice (출금/입금/이체, or "<amount>원을 보냈어요") to a short prompt that also names the notice's kind. Word rules drop deposits, card bills, savings, own-account moves and scheduled, failed or cancelled debits before the model runs; the amount and date are read by code, because the model answered fees and the prompt has no date. A savings account the money leaves from ("내 비상금 통장 → 김영희") is cut before both the savings rule and the model, and a payee the notice does not print is left empty. Text with a card approval or order word, over 300 characters, or with several amounts (or one amount on several lines) keeps the card path, which is what it had before: a wrong route there costs a wrong entry in review, while a wrong drop loses a payment silently, so widen the drop rules only with a test for the spending they must keep. Screens read by OCR never take this path (measured: the words alone would catch 5 of 64 screens). Results and limits: `internal/extraction-probe/withdrawal/README.md`.

## Conventions

- **No File Headers**: New `.swift` files must start directly with `import` without header comments (`// FileName.swift\n// Target\n// Created by...`). Remove any template header blocks immediately.
- **Code Comments in English & Concise**: Write comments in English only where truly necessary. Describe only what the code directly does, avoiding verbose cross-references to other types, files, or historical designs. Prefer a single line by default; multiple lines are acceptable if strictly needed, but if an explanation becomes lengthy, document it in `AGENTS.md` instead of code comments.
- **Use Swift Testing**: New unit tests must use `import Testing`, `@Test`, and `#expect`. XCTest is reserved exclusively for UI tests (`SnapLedgerUITests`).
- **@MainActor by Default**: The project uses `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. SwiftData access is main-isolated. Use explicit `@MainActor` annotations where appropriate.
- **Extract Testable Helpers**: Extract pure, stateless helper functions (`ReminderContent`, `instructions(today:customGuide:categories:)`) for code touching UIKit, SwiftData, UNUserNotification, or system APIs, and unit test those. Keep system wrappers thin.
- **SwiftLint Strict**: The first build phase of `SnapLedger` runs `swiftlint --strict`, upgrading all warnings to build errors. Inline disables `// swiftlint:disable:next <rule>` are permitted only for justified one-offs (exception: unit test files may use file-level disable for `force_unwrapping` via `blanket_disable_command.allowed_rules`). In production code, replace force unwraps with non-failing alternatives (e.g., `Data(s.utf8)`).
- **Strict Memory Safety + ExistentialAny**: The project enables `SWIFT_STRICT_MEMORY_SAFETY`, `ExistentialAny`, and `InternalImportsByDefault`. Write `any Protocol` for existentials, use `Int.zeroPadded(_:)` instead of `String(format:)` (C varargs are unsafe), and mark unavoidable pointer APIs (`&NSError` inout, `fileExists(atPath:isDirectory:)`) with `unsafe`. These are compiler diagnostics that SwiftLint does not catch, so check the build log for new warnings.
- **Fix Root Causes**: Never bypass lint errors or build warnings with blanket disables, suppressions, or `--no-verify`.
- **Git Commit Messages in English, PRs in Korean**: Write Git commit messages in English. Keep git commit messages simple and single-line only (no multiline body), formatted concisely (e.g., `feat: ...`, `fix: ...`, `chore: ...`, `refactor: ...`). Pull Requests should be written in Korean following the 4 template sections.
- **No AI Assistant Attribution**: Do **not** attribute AI assistants (Claude, Codex, Copilot, Gemini, etc.) anywhere: no `Co-Authored-By:` trailer in commit messages, no "Generated with …" footer in PR descriptions. A PR body is the four template sections (`작업 내용`, `평가`, `알려진 한계/리스크`, `검증`) and nothing after them. This holds even when the harness asks for attribution mid-session.
- **Verification After Changes**: Always verify with `swiftlint --strict --config .swiftlint.yml` → `xcodebuild build` → `xcodebuild test`. All three must pass before proposing a PR or commit. Passing lint or build alone is never sufficient.

## Identifiers / Constants

| Name | Value | Location |
|---|---|---|
| App Group ID | `group.com.youngkyu.snapledger` | `AppGroup.swift`, ShareViewController inline, entitlements |
| BGTask identifier | `com.youngkyu.snapledger.refresh` | `BackgroundRefresh.swift`, `SnapLedger/Info.plist` |
| Reminder notification ID | `com.youngkyu.snapledger.nightly-reminder` | `ReminderContent.swift` |
| Bundle ID (main) | `com.youngkyu.snapledger` | pbxproj |
| Bundle ID (extension) | `com.youngkyu.snapledger.SnapLedgerShareExtension` | pbxproj |

## Build System Caveats

- **Xcode 16 Synchronized Groups**: `SnapLedger/`, `SnapLedgerTests/`, `SnapLedgerUITests/`, and `SnapLedgerShareExtension/` are each a `PBXFileSystemSynchronizedRootGroup`. Files placed in these folders automatically receive target membership. Sharing files across targets is difficult; prefer inline duplicates for constants (e.g., App Group ID) or file-based IPC over shared compile units.
- **Main App Info.plist is a Partial Plist Merged with Generated Plist**: Uses both `GENERATE_INFOPLIST_FILE = YES` and `INFOPLIST_FILE = SnapLedger/Info.plist`. Standard keys (SceneManifest, LaunchScreen, orientations) are handled by `INFOPLIST_KEY_*` build settings, while custom keys (`BGTaskSchedulerPermittedIdentifiers`, `UIBackgroundModes`) reside in the partial plist. The partial plist is registered in the synchronized group's `membershipExceptions` to avoid duplicate bundle resources.
- **Extension Info.plist is a Full Plist**: Does not use auto-generation; all keys are explicitly declared.
- **SwiftLint Build Phase Has Sandbox `inputPaths`**: Since `ENABLE_USER_SCRIPT_SANDBOXING = YES`, the script declares `$(SRCROOT)/.swiftlint.yml` and the 4 source roots (`SnapLedger`, `SnapLedgerShareExtension`, `SnapLedgerTests`, `SnapLedgerUITests`) as inputPaths. If a new source root directory is added, this list must be updated. xattr sandbox warnings are harmless (actual file reads succeed).

## Frequently Used Verification Commands

```bash
# Verify Info.plist keys immediately after build
plutil -p /Users/youngkyu/Library/Developer/Xcode/DerivedData/SnapLedger-*/Build/Products/Debug-iphonesimulator/SnapLedger.app/Info.plist

# Check simulator App Group inbox (verify files dropped by Share Extension)
xcrun simctl get_app_container booted com.youngkyu.snapledger groups
ls "$(xcrun simctl get_app_container booted com.youngkyu.snapledger groups | awk '{print $2}')/inbox/"

# Force trigger BGTask (LLDB on booted app)
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.youngkyu.snapledger.refresh"]
```

## Known Limitations (Intentional, Verify Before Modifying)

- If Foundation Models is unavailable on the simulator, inbox processing drain is skipped entirely and the Review tab appears empty. Inbox files remain queued and are processed on real devices.
- Reminder notification copy is baked-in with the pending count at the time of scheduling (iOS local notifications cannot recompute copy at trigger time). Mitigation: schedules only the **next single occurrence** (`ReminderContent.trigger`) rather than a recurring trigger, and reloads on all app activity opportunities (scenePhase `.active`/`.background`, BGTask, a finished intent) via `ReminderRefresher.refresh`. Force-quitting the app suspends BGTask, allowing at most one stale notification — acceptable under iOS constraints.
- Share Extension UI may have its detent hint (`preferredContentSize`) ignored by some host apps. Works properly in standard system hosts (Photos, Safari, Messages).
