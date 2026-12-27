# Extraction rules: reasons and measurements

Why the code in `SnapLedger/Services/ExtractionRules*.swift`, `CandidateHeuristics.swift`, `PaymentText.swift` and
`ExtractionService.swift` does what it does. Read the section for a rule before changing that rule. `AGENTS.md` keeps
only the short version; how to measure a change is in [README.md](README.md), and bank notices are in
[withdrawal/README.md](withdrawal/README.md).

## Source Text Is Fitted to the Context Window (`extract`)

Korean text measures about one token per character, the prompt (instructions + schema) takes about 1,900 tokens before any custom guide, and the response grows with the input — so a 2,000-character receipt overflowed a 4,096-token window. `extract` measures the prompt with `tokenCount` (iOS 26.4+; a fixed 1,000 characters before that) and leaves `responseTokenReserve` for the answer, which `.maximumCount` on `transactions` and `items` keeps bounded and stops runaway item lists.
Over-long text keeps whole lines from its head and tail, since receipts put the total last.
Every item becomes its own entry, so when the source was cut or `items` hit its cap the breakdown is dropped and the receipt saves as one entry at its total (`dropPartialItems`).
The gate and candidate pools in `PendingProcessor` still see the full text.

## Year Resolution Depends on Whether the Source Text States One (`normalize`)

`hasExplicitYear` requires a date separator (`2026-09-13`, `2026년`) so amounts, times, and card numbers are not read as years.
When the text states no year the model's year carries no information and is discarded — `snapYearToNearest` rebuilds the date from month/day on today's year, stepping back one year only if that lands more than 2 days in the future (timezone slack).
When the text does state a year it may legitimately be old (a scanned receipt), so `normalizeYear`'s ±1 year correction applies instead.
Snapping replaced a single-step correction that left dates two or more years off uncorrected.

## Item Breakdowns and Duplicate Rows Are Cleaned (`normalize`)

Every item becomes its own `"<merchant> - <item>"` entry, and the model (measured on macOS 27) answers notifications with the prompt's placeholder item or with the payment itself as one item.
A placeholder item clears the whole breakdown but keeps the transaction (`droppingExampleItems`); only a placeholder merchant drops it.
An item named after a bookkeeping line (인센티브, 잔액, 누적, 적립, 포인트, 캐시백, 마일리지, 한도) is dropped when the payment stands without it — nothing else is listed and no such item carries the payment's amount, or the other items add up to it — so a local-currency notification's incentive line no longer replaces the payment while a receipt product such as "포인트 니트" stays (`droppingNonSpendingItems`, before folding, which would otherwise move an incentive into the amount).
A lone item is folded into its transaction when its name matches the merchant (ignoring case and spacing, or with extra trailing words such as a branch name), or when it names a merchant-less transaction whose amount it repeats; folding keeps the item's amount, which is what the entry saved before (`foldingRestatedItem`).
A lone item with a distinct name stays when its name is printed in the source text, because it is sometimes the real merchant (the model can take a card product name such as `삼성법인` as the merchant); it is folded when it repeats the payment's amount under a made-up name — only status words (결제, 완료, 승인, 일시불, 할부), or a word the source text does not hold, such as "카페 음료" on a card approval (`isMadeUpItemName`; the name is looked up whole and then word by word, ignoring spacing).
A status label is never moved up into an empty merchant.
After card issuer names are cleared, a bare row (no merchant, no items) repeating a named row's amount on its date or with no date of its own (a receipt's approval line, which comes back undated) and an empty row beside rows with data are dropped (`droppingRedundantTransactions`); a row with items is never dropped, since each item is an entry.

## Merchants on Mixed Screens Come From the Payment's Own Line (`CandidateHeuristics`, `PaymentText.isCardIssuerName`)

A payment banner over a home screen, web page or chat often comes back with the issuer or card-app title as the merchant ("현대카드", "삼성", "LOTTE"). `normalize` clears issuer names — the prefix list plus exact short names, exact so "삼성서울병원" survives — and `CandidateAutoFill` refills the merchant from that transaction's candidates.
Lines holding a date or time are not discarded: the name after the last date/time ("10/10 12:41 찌개애감동") is taken and ranked before plain lines, so time-only lines such as status-bar clocks no longer fill the merchant.
A time token includes seconds and AM/PM, a weekday right after a date ("10/09(금)") is dropped from the name, and a candidate needs at least one letter (a widget's "16°" never qualifies).
Each transaction first looks next to its own amount (that line's easy-pay layout `<amount>원 · <name>` / `<name>에서 <amount>원`, or a date/time line within the next two lines; on a card approval's amount line (승인/일시불/할부), a date/time that names nothing takes the line between it and the amount, else the line below it, skipping clocks and "1분 전"; elsewhere a list's next entry sits there), so two banners do not share one merchant.
In text with a card approval word, the cardholder's name before "님" (masked or not, but not "님에게"/"님이", which name a transfer's other party) and the card product between "님," and "승인" are cleared like issuer names (`isCardholderGreeting`); measured on macOS 27, Hyundai's "<name> 님, 현대 Z work 승인 / <amount>원 일시불, M/D HH:mm / 네이버페이" came back with the name or the product as the merchant in all 28 runs, since the prompt calls pay providers non-merchants.
A greeting line without "님" ("현대 Z work 승인" alone) still keeps the product.
A prompt sentence listing non-spending amounts was measured and dropped: it lifted banner screens but made the model answer the issuer on KakaoTalk card-channel approvals.

## An Empty or Unprinted Date Is Read From the Source Text (`sourceDate`)

The model sometimes leaves `date` empty although the text prints one (measured on macOS 27: 13/13 runs on three inputs such as `11.24` on the amount line or `11/15` on the line below it; the cause is not isolated, since the same date in another layout came back), and `PendingProcessor` then saves today, which hides the error for same-day notifications and breaks past ones. `normalize` fills such a date from the amount's line or the two below it (only the amount's line when several payments came back, and none when the amount's lines disagree), else from the text's only date, before the year step.
Dates count as `2026-11-24`, `11월 24일`, or a bare `11/24`/`11.24` followed by a time or weekday (or `11/24` ending its line) — the model leaves dateless text empty, so a looser pattern turned ratings, weights, percentages and addresses ("★4.9", "1.5 kg", "연 4.5%", "역삼동 12-3") into past dates.
A date the model gave is replaced only when the text prints its month and day nowhere, in any form (`monthDayIsWritten`: M/D, M.D, M-D, M월 D일), a date sits next to that payment's amount (`anchoredOnly`, never the text's only date, so a dateless "지금" banner does not take a news article's date; lines below stop at another payment's amount, so a stacked banner keeps its own), and that date, after the year step, falls within the 90 days up to today (`resolvedDate`; a payment is not in the future, so a screening, arrival or due date beside the amount — "12/24(목) 19:30", "12/04(금) 도착", "할부 2/3" — leaves the model's today in place instead of becoming last year's date): measured on macOS 27 (2026-12-20), the model answered the prompt's today instead of the printed date in 15 of 17 runs on four card approvals dated before today, and October's recorded holdout3 answers show the same (dates 48/68 → 55/68 on replay, nothing else changed; `results/2026-12-20-model-date-today.txt`).

## Extracted Dates Are Stored at Local Noon (`ExtractionRules.parseDate`)

months and days are read back with `Calendar.current`, so UTC midnight landed on the previous day west of UTC.

## Placeholder Echo Retry (`retryingOnExampleLeak`)

When every transaction copies the prompt's placeholder merchant, `extract` asks once more in a new session; the second answer stands either way.

## Known gaps

- An SMS or notification greeting without "님" keeps the card product as the merchant.
- A page indicator ("1/3") or a delivery or due date can read as a date.
- Cases and counts: `results/2026-12-02-cardholder-date-replay.txt`, `results/2026-12-20-model-date-today.txt`,
  `results/2026-10-13-holdout3-gate.txt`.
