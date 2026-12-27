# AGENTS.md

This file guides future AI assistant sessions through the SnapLedger codebase. It compresses key conventions, architecture, and build workflows so a new session can become productive quickly.

## One-Line Project Summary

A Korean personal finance app built on iOS 26 and Apple Intelligence. Receives card payment notification screenshots, receipt photos, or shared payment-notification text via the share sheet → Vision OCR (images only) → structured extraction via Foundation Models → user review → saved to CloudKit-backed SwiftData (single source of truth). If the user designates a storage folder, exports one-way monthly CSVs (optional, for backup & AI analysis).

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

- **CI is GitHub Actions** (`.github/workflows/ci.yml`): `swiftlint --strict`, an unsigned Release build, and `xcodebuild test` on every PR and push to `main`, plus a second job for actionlint and the release script tests. Both job names are required status checks, so renaming one blocks every merge. The Release build is the only check before Xcode Cloud that compiles without `DEBUG`.
  - **Runner is `xcode-27`** (public preview), matching local and Xcode Cloud (Latest Release). Its iOS 27 simulators have no iPhone 17 Pro, so the test destination is `iPhone 18 Pro`. The pinned actionlint does not know the label, so `.github/actionlint.yaml` registers it; drop that file once an actionlint release lists `xcode-27`.
  - **`codeql-swift.yml` runs weekly and on demand** (`gh workflow run codeql-swift.yml`), not on push: a run takes 20–30 minutes. It **stays on `macos-26` with `xcode-version: '26'`** (Swift 6.3) because CodeQL supports Swift only up to 6.3. Move both to `xcode-27` / `latest-stable` once CodeQL supports Swift 6.4.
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

Each target is one top-level folder: `SnapLedger/` (app), `SnapLedgerShareExtension/`, `SnapLedgerTests/` (mirrors the app's folders) and `SnapLedgerUITests/` (App Store screenshot cuts; skipped unless `scripts/capture_screenshots.sh` runs them). List a folder to see its files. What the names do not say:

| File | Know before touching it |
|---|---|
| `App/SnapLedgerApp.swift` | The local store stays unnamed (`default.store`) and the cloud store stays in the App Group, or users lose sight of their data. `prepareLocalStore` creates the `AppSettings` row (views only read it) and seeds the default categories once per install (`hasMigratedToCloudStore`), so presets the user deleted stay deleted. |
| `Models/AppSchema.swift` | Register every new `@Model` here. Cloud models need a default for each non-optional attribute and allow no relationships or unique constraints. |
| `Services/PendingProcessor.swift` | The pipeline: inbox → OCR or text → payment-signal gate → extraction → `ParsedEntry`. `DrainState` allows one drain per process; a request during a drain makes it run once more. A failed extraction runs again once, when the Review tab next becomes active. |
| `Services/PaymentText.swift` | Issuer names, approval words and amount lines, shared by the heuristics, the rules and bank notices. |
| `Services/SaveCoordinator.swift` | A failed save undoes only its own changes, because the review editor edits entries in place on the same context. |
| `Services/CategoryPresetStore.swift` | Cloud records plus the `AppSettings.categoryPresets` cache that extraction reads; call `refreshCache` after a change. |
| `Services/ReviewQueue.swift` | The one count behind the title, tab badge, icon badge and reminder. |
| `Services/ReconciliationRow.swift` | Read rows for a sum only through `current(for:)`, which lists synced copies of an item once. |
| `Services/ReconciliationStore.swift` | A failed read must block editing: saving an empty draft deletes the month. `saveEdits` writes only what changed since the screen loaded. |
| `Services/SampleData/` | DEBUG only: screenshot fixtures behind the iCloud gate and `-SeedSampleData`. |
| `Storage/ExportFolderFiles.swift` | `replaceCSV` with no lines deletes the file, so a failed fetch must throw rather than pass an empty list. |

## Key Architectural Decisions

1. **Share Sheet → Inbox File → Main App Reconcile**
   The Share Extension does not create `PendingImage` rows directly. It writes files to `App Group container/inbox/`, shows the result for about a second and closes. The main app reconciles the inbox on launch, foreground transition, or BGTask execution via `PendingProcessor.reconcileInbox`, creating `PendingImage` rows for any unmapped files. This design avoids sharing `.swift` files across target memberships under Xcode 16 `PBXFileSystemSynchronizedRootGroup` — the extension only needs an inline App Group identifier constant without depending on SwiftData.
   - **Images and Text Share the Same Inbox**: The extension accepts images (`NSExtensionActivationSupportsImageWithMaxCount`) and plain text (`NSExtensionActivationSupportsText`; the dictionary keys are OR'd, so the extension appears in both share sheets). Shared text is written as `UUID.txt` (trimmed, capped at 2,000 characters by `ShareViewController.maxTextLength` — `InboxPayload.maxTextLength` on the app side, since the targets share no code — to keep whole articles out of the inbox; fitting the model is the extraction service's job, see Decision 4). An item's text is used only when none of its images reached the inbox, so a post with a screenshot plus a caption stays one entry; `attributedContentText` is the last fallback for apps that attach no provider. The + menu's paste follows the same rule (`ClipboardImport`): pasteboard images first, else its text as `UUID.txt`; a read the paste prompt denied reports that instead of an empty clipboard. `InboxPayload.isText` routes `.txt` files past OCR straight into the payment-signal gate; everything after that is the same pipeline, so the only text-specific piece is the review preview (`InboxTextView` instead of the image). A failed row that held no payment sets `PendingImage.foundNoPayment`, which hides "다시 시도"; the message strings kept in `PendingImage` only recognize rows failed by versions up to 1.6.

2. **Guard Foundation Models**
   Always check `FoundationModelsExtractionService.isAvailable`. If unavailable, `PendingProcessor.drain` returns at once, and the intents (`InboxIntentRunner`) report "Added to queue" instead. Note that Apple Intelligence may be unavailable in simulators, requiring on-device testing.

3. **One Container, Two Stores in the App Group**
   `SnapLedgerApp.makeContainer` opens an unnamed local store (`AppSchema.localModels`) and a `"cloud"` store synced through CloudKit (`cloudModels`), falling back to an unsynced cloud store when CloudKit cannot start. Unit tests get an in-memory container. Intents run in the app process and receive the app's own container through `AppDependencyManager` (`SnapLedgerApp.provideToIntents` → `@Dependency var modelContainer`), cloud store included, so learned categories reach them. They work in a fresh `ModelContext`, so their saves carry only their own changes, never a review edit in progress on `mainContext`.

4. **Extraction: Measure First, Then Change (`ExtractionService`, `ExtractionRules*`, `CandidateHeuristics`)**
   Unit tests pin the post-processing, not the model. Judge a prompt, schema or rule change with `internal/extraction-probe/` (its README has the commands; adoption gates are fixed before measuring). Before changing a rule, read its section in `internal/extraction-probe/RULES.md`.
   - **Prompt**: `FoundationModelsExtractionService.instructions(today:customGuide:categories:)` holds the rules, and the `@Guide` texts in `PaymentExtraction.swift` repeat some of them, so change both. The user's guide goes last and wins. A sentence listing non-spending amounts was measured and dropped: with it, KakaoTalk card approvals answered the issuer as the merchant.
   - **Context window**: Korean text costs about one token per character, and prompt plus schema about 1,900 of 4,096 tokens. A longer prompt, `maximumItems` or `maximumTransactions` eats the source text or `responseTokenReserve`. When the source was cut or the item cap reached, the receipt saves as one entry at its total. `normalize` sees the cut text; the gate and the candidates see all of it.
   - **Items**: every item becomes its own entry, so dropping or folding one changes what is saved. The order in `normalize` matters: bookkeeping items (an incentive line) must go before folding, or they become the amount. A lone item whose name is printed in the text may be the real merchant.
   - **Merchants**: short issuer names match exactly, never by prefix ("삼성서울병원" is a merchant). `normalize` clears issuer and cardholder names, and `CandidateAutoFill` refills the merchant from that payment's own lines.
   - **Dates**: the model copies the prompt's today. A date it gave is replaced only when the text prints it nowhere, another date sits beside the amount, and that date is within the past 90 days. A looser date pattern turns ratings, weights and addresses into dates.

5. **Dynamic Category List**
   `AppSettings.categoryPresets` (user-editable) is injected directly into the prompt. The model is soft-constrained to pick from this list.

6. **CSV Writes Protected by NSFileCoordinator**
   All three writers go through `ExportFolderFiles.replaceCSV`, which rewrites the month's whole file (BOM, header, rows) under `.forReplacing`, or deletes it when the month has no rows. Months are integer keys (`MonthKey`, YYYYMM) everywhere; only the file name spells them `YYYY-MM`.

7. **CSV is a One-Way Export Backup (`SyncCoordinator`) — CloudKit as Source of Truth**
   CloudKit-backed SwiftData is the source of truth for the ledger; settings and the review queue stay on the device. CSVs are **export-only backups across 3 kinds (expenses, reconciliation, budget)**, not a source of truth. The app never reads them back into the store.
   - **Export (App → File)**: Save, edit, delete, and reorder operations trigger a **best-effort** rewrite of the affected month's CSV. If no folder is configured or writing fails, the commit remains successful — `CSVFolderAccess.exportBestEffort`, called by `SaveCoordinator` (expenses + that month's budget), `ReconciliationStore` (reconciliation + that month's budget) and `CategoryBudgetStore` (budget edits). CSV export is completely optional, so data remains secure in CloudKit even without a configured folder.
   - **Entry Point**: **Settings → Storage Folder row** → `FileSyncView` ("Storage Folder"). Offers **Export All** (`SyncCoordinator.exportAll`, backfilling all app months for expenses, reconciliations, and budgets into the folder) and **Change Folder**. Export All first lists `expenses|reconciliations|budgets-YYYY-MM.csv` files whose month has no data (`staleExports`); when there are any, a confirmation dialog offers to delete them (`pruneStale: true`) or to export only. A kind with no data at all is never pruned (`staleExportNames`), because a store that has not synced yet looks empty; months of a partly synced kind can still be listed, which the dialog warns about. Selecting a new folder backfills **without** pruning. Every fetch on the export path throws on failure (never `(try? fetch) ?? []`), because the writers delete a month's file when given no rows.
   - **Deleted / Moved Folder Handling**: Even if a security-scoped bookmark resolves, the physical directory may no longer exist → verified via `SyncCoordinator.isFolderReachable` (`BookmarkStore.isReachableDirectory`). `FileSyncView` presents a "Folder not found + Change Folder" banner. Export routines quietly skip missing/unreachable folders (best-effort).

8. **Category Budgets Auto-Carry Forward via `effectiveFrom` (`CategoryBudget` / `CategoryBudgetStore`)**
   Budgets do not create rows for every month. `CategoryBudget(category, monthlyLimit, effectiveFrom)` automatically repeats each month from `effectiveFrom` until the next change. The effective limit for a month is the latest row where `effectiveFrom <= month` (`CategoryBudgetStore.resolveLimit`). Clearing a limit is represented by a `monthlyLimit = 0` tombstone starting in that month (preserving historical limits). Two devices that set one month before syncing leave two rows for it: the latest `updatedAt` wins on every device, and an edit writes every copy and deletes none. The next-month row that a past-month edit adds is dated 1970, so it never beats a limit someone typed. The ledger tab ("월간 요약", `LedgerTabView`) restricts navigation to months up to the current month because future months are not locked.
   - **Budget CSV is a Monthly Effective Limit Snapshot (`budgets-YYYY-MM.csv`)**: Header `카테고리,한도`, UTF-8 with BOM. `CategoryBudgetStore.resolveAll` flattens carryover at export time and writes only categories with an effective limit > 0 in preset order (off-list items alphabetical at the end). One-way best-effort export (piggybacking on expense/reconciliation saves and budget edits; `SyncCoordinator.exportAll` backfills `[earliest effectiveFrom ... current month]`, extended to the latest entry's month because saving a future-dated entry writes that month's file). Does not store actual spending or usage percentages — AI calculates those by joining with `expenses-*.csv`. If a month has no active limits, no file is written and any existing file is deleted.

9. **Monthly Reconciliation Splits Header + Item Models (`MonthlyReconciliation` + 5 item models / `ReconciliationStore` / `ReconciliationCSV`)**
   A monthly reconciliation uses `MonthlyReconciliation` (monthKey + monthly note) as the header, with amounts split into `IncomeItem`, `CardUsageItem`, `SavingsItem`, `AccountMonthlyBalance`, and `CashAdjustment`. On entering the view, `ReconciliationStore.carryForwardDraft` prefills stable values from the prior month (account names & baseline balance, income/savings names + amounts; adjustments prefill names with 0 amounts; cards prefill this month's amount with 0 and `previousAmount` with last month's usage, since that bill is withdrawn this month).
   - **Items Keep Their `id` Across Saves and Months**: CloudKit merges edits per record, so a save updates the row of every item that stays instead of deleting and reinserting the month, and a carried-over item keeps last month's `id`. Two devices that fill in one month before syncing still store two rows, but with the same `(monthKey, id)`; `current(for:)` reads them as one. A save never deletes a copy of an item that stays (each device would delete the other's and leave none); it writes an edited item to every copy, and changes only `sortOrder` for a moved one, so an untouched row does not look newer than an amount entered elsewhere. The winner must be the same on every device: the latest `updatedAt` (`markPrefilled` dates untouched prefill to 1970), and for `AccountMonthlyBalance` and `CashAdjustment`, which store no edit time, entered values over prefill and then the larger value. Read rows for a sum only through `current(for:)`. A new `updatedAt` on those two would need a CloudKit production schema deployment.
   - **Summary and Verdict Centralized in `ReconciliationSummary` (pure)**: Calculates `actualSpending`, `recordedSpending`, difference, and `isReconciled(status:)` in one place so the ledger tab and reconciliation view reach identical conclusions. An in-progress month is considered "in progress" only after the user enters actual numbers (closing balance != opening balance, or this month's card usage); prior to that, the views show 0 for `actualSpending` to hide prefill noise. `previousAmount` is deliberately excluded from that test because carry-forward prefills it. Closed past months are finalized if saved data exists.
   - **Reconciliation CSV is AI-Friendly (`reconciliations-YYYY-MM.csv`)**: 6 columns `종류,항목,계좌,방향,금액,메모`, UTF-8 with BOM, RFC 4180 escaping. Designed to be self-describing in Korean since the primary consumer is AI — no date column (all reconciliation models are month-scoped), account balances unfold into opening/closing/interest rows, a card's prior bill unfolds into its own `전월카드대금` row and monthly note is preserved with type `월메모`. One-way export-only (`SyncCoordinator+Reconciliation.exportReconciliationMonths`, best-effort), identical to expense CSV.

10. **History Calendar Animations Inside a List (`HistoryCalendarView`)**
   The month slide is a `.push` transition on the grid inside a `List` row, and `List` drops it in three cases measured on the simulator: a non-animated change landing in the same update as the animated one (so the direction is set first and the month changes on the next main-actor tick), rows in another section or a toolbar item being inserted or removed while it slides (so the selected day is kept across months and the CSV button is disabled rather than hidden), and a grid that re-measures (so it is a fixed 6×7 with fixed-height cells). To check motion, set the animation to `.linear(duration: 8)` and screenshot right after tapping; screenshots land 2–3 s late.

11. **Intents Queue Through the Drain (`InboxIntentRunner`)**
   Automations can fire several intents at once, so an intent writes its file and row, starts a drain in an unstructured `Task` (no intent's time limit can cut off a file another intent queued), and polls its own row by filename in fresh contexts for up to 20 s, under the system's 30 s intent limit. `DrainState` keeps extraction to one model session at a time; a file still waiting at the deadline reports "queued" and the app finishes it. The text intent queues only text with a payment signal (`IntentTextInput`) and flags its rows `discardsWhenNothingFound`: text that passes the loose gate (a comma number, "결제") yet yields no payment is deleted with its file, and the dialog reports the skip. A thrown extraction stays a retryable failed row, and image rows keep their failed row for manual entry. Cross-channel duplicates (SMS, push, Wallet) and cancellation or billing notices reach review like any other entry.

12. **Bank Notices Take Their Own Path, From Text Only (`extractSharedText`, `BankNoticeRules`)**
   The card prompt reads every deposit, card bill and savings transfer as spending, so `PendingProcessor` hands `.txt` files to `extractSharedText`, which routes text that reads as one bank notice (출금/입금/이체, or "<amount>원을 보냈어요") to a short prompt that also names the notice's kind. Word rules drop deposits, card bills, savings, own-account moves and scheduled, failed or cancelled debits before the model runs; the amount and date are read by code, because the model answered fees and the prompt has no date. A savings account the money leaves from ("내 비상금 통장 → 김영희") is cut before both the savings rule and the model, and a payee the notice does not print is left empty. Text with a card approval or order word, over 300 characters, or with several amounts (or one amount on several lines) keeps the card path, which is what it had before: a wrong route there costs a wrong entry in review, while a wrong drop loses a payment silently, so widen the drop rules only with a test for the spending they must keep. Screens read by OCR never take this path (measured: the words alone would catch 5 of 64 screens). Results and limits: `internal/extraction-probe/withdrawal/README.md`.

## Conventions

- **No File Headers**: New `.swift` files must start directly with `import` without header comments (`// FileName.swift\n// Target\n// Created by...`). Remove any template header blocks immediately.
- **Code Comments in English & Concise**: Write comments in English only where truly necessary. Describe only what the code directly does, avoiding verbose cross-references to other types, files, or historical designs. Prefer a single line by default; multiple lines are acceptable if strictly needed.
- **Where Explanations Go**: A rule's reason goes in a short comment at the code. Measurements and history go in the nearest `internal/` document. `AGENTS.md` gets only what someone must know before opening the file.
- **Use Swift Testing**: New unit tests must use `import Testing`, `@Test`, and `#expect`. XCTest is reserved exclusively for UI tests (`SnapLedgerUITests`).
- **@MainActor by Default**: The project uses `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. SwiftData access is main-isolated. Use explicit `@MainActor` annotations where appropriate.
- **Extract Testable Helpers**: Extract pure, stateless helper functions (`ReminderContent`, `instructions(today:customGuide:categories:)`) for code touching UIKit, SwiftData, UNUserNotification, or system APIs, and unit test those. Keep system wrappers thin.
- **SwiftLint Strict**: The first build phase of `SnapLedger` runs `swiftlint --strict`, upgrading all warnings to build errors. Inline disables `// swiftlint:disable:next <rule>` are permitted only for justified one-offs (exception: unit test files may use file-level disable for `force_unwrapping` via `blanket_disable_command.allowed_rules`). In production code, replace force unwraps with non-failing alternatives (e.g., `Data(s.utf8)`).
- **Strict Memory Safety + ExistentialAny**: The project enables `SWIFT_STRICT_MEMORY_SAFETY`, `ExistentialAny`, and `InternalImportsByDefault`. Write `any Protocol` for existentials, use `Int.zeroPadded(_:)` instead of `String(format:)` (C varargs are unsafe), and mark unavoidable pointer APIs (`&NSError` inout, `fileExists(atPath:isDirectory:)`) with `unsafe`. These are compiler diagnostics that SwiftLint does not catch, so check the build log for new warnings.
- **Fix Root Causes**: Never bypass lint errors or build warnings with blanket disables, suppressions, or `--no-verify`.
- **Git Commit Messages in English, PRs in Korean**: `main` takes squash merges, so it carries the Korean PR titles. Write Git commit messages in English. Keep git commit messages simple and single-line only (no multiline body), formatted concisely (e.g., `feat: ...`, `fix: ...`, `chore: ...`, `refactor: ...`). Pull Requests should be written in Korean following the 4 template sections.
- **No AI Assistant Attribution**: Do **not** attribute AI assistants (Claude, Codex, Copilot, Gemini, etc.) anywhere: no `Co-Authored-By:` trailer in commit messages, no "Generated with …" footer in PR descriptions. A PR body is the four template sections (`작업 내용`, `평가`, `알려진 한계/리스크`, `검증`) and nothing after them. This holds even when the harness asks for attribution mid-session.
- **Verification After Changes**: Always verify with `swiftlint --strict --config .swiftlint.yml` → `xcodebuild build` → `xcodebuild test`. All three must pass before proposing a PR or commit. Passing lint or build alone is never sufficient.

## Identifiers / Constants

| Name | Value | Location |
|---|---|---|
| App Group ID | `group.com.youngkyu.snapledger` | `AppGroup.swift`, ShareViewController inline, entitlements |
| iCloud container | `iCloud.com.youngkyu.snapledger` | `ICloudAccount.swift`, entitlements |
| BGTask identifier | `com.youngkyu.snapledger.refresh` | `BackgroundRefresh.swift`, `SnapLedger/Info.plist` |
| Reminder notification ID | `com.youngkyu.snapledger.nightly-reminder` | `ReminderContent.swift` |
| Bundle ID (main) | `com.youngkyu.snapledger` | pbxproj |
| Bundle ID (extension) | `com.youngkyu.snapledger.SnapLedgerShareExtension` | pbxproj |

## Build System Caveats

- **Xcode 16 Synchronized Groups**: `SnapLedger/`, `SnapLedgerTests/`, `SnapLedgerUITests/`, and `SnapLedgerShareExtension/` are each a `PBXFileSystemSynchronizedRootGroup`. Files placed in these folders automatically receive target membership. Sharing files across targets is difficult; prefer inline duplicates for constants (e.g., App Group ID) or file-based IPC over shared compile units.
- **Main App Info.plist is a Partial Plist Merged with Generated Plist**: Uses both `GENERATE_INFOPLIST_FILE = YES` and `INFOPLIST_FILE = SnapLedger/Info.plist`. Standard keys (SceneManifest, orientations, `ITSAppUsesNonExemptEncryption`) are handled by `INFOPLIST_KEY_*` build settings, while custom keys (`BGTaskSchedulerPermittedIdentifiers`, `UIBackgroundModes`, `UILaunchScreen`) reside in the partial plist. The partial plist is registered in the synchronized group's `membershipExceptions` to avoid duplicate bundle resources.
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
