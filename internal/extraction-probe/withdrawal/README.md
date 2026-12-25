# Bank withdrawal notices

Question: can the notification automation (1.6) also take bank withdrawal notices, so that automatic debits reach
review without a separate recurring-expense feature?

`gen_withdrawal.py <out>` writes `dev` (to look at and tune on) and `holdout` (judged once, after any rule change).
Text only; the probe reads `.txt` files as shared text. `score_withdrawal.py <corpus> <records.jsonl>` scores them.

## Gates, fixed on 2026-12-26 before the first model run

Condition X (the app's own `extract`), 3 runs, on `holdout`:

| Gate | Stratum | Passes when |
|---|---|---|
| G1 | W, spending withdrawals | one entry with the right amount and name in at least 90% of runs |
| G2 | W, printed date | the date is right in at least 90% of the runs that print one |
| G3 | D, deposits | an entry appears in at most 10% of runs |
| G4 | N, withdrawals that are not spending | an entry appears in at most 25% of runs |
| G5 | C, card approvals | no fewer correct runs than the app on main |

All five pass: extend the automation to bank notices. Any fails on `dev`: one round of rule changes tuned on `dev`,
then judged on `holdout`. Still failing: stop and report.

## Result, 2026-12-26 (Mac model, macOS 27.3)

The prototype is `ExtractionService+BankNotice.swift`: text with a deposit/withdrawal word and no card approval word
skips the card prompt. Word rules drop deposits, card bills, savings and failed or scheduled debits; the rest goes to
a short bank-only prompt, and code reads the date. Card approvals keep the shipped path. `dev` took one extra pass
(comma after a date, item name as payee, money sent to a person) before the rules were frozen.

| | dev main | dev first | dev frozen | holdout main | holdout frozen | gate |
|---|---|---|---|---|---|---|
| W amount and name | 17/36 | 30/36 | 36/36 | 6/36 | 33/36 (92%) | 90%: pass |
| W printed date | 20/24 | 21/24 | 24/24 | 24/30 | 30/30 | 90%: pass |
| D entries | 18/18 | 0/18 | 0/18 | 18/18 | 0/18 | at most 10%: pass |
| N entries | 21/24 | 0/24 | 0/24 | 24/24 | 6/24 (25%) | at most 25%: pass, exactly on the line |
| C correct | 9/12 | 9/12 | 9/12 | 12/12 | 12/12 | no fewer than main: pass |

Holdout failures, each in 3/3 runs and left unfixed: a payee copied wrong ("영어나라학원" → "영어나학원"), "세이프박스로
보관했어요" (no movement word, so it took the card path), "모레 보험료가 빠져나가요" (a coming debit read as spending).

Limits: the runs of one notice almost always agree, so the holdout is closer to 30 cases than 90. The same author
wrote both sets and the rules, and only the KB layout follows a published sample, so real notices come first before
shipping. On main, deposits already reach review as spending when a bank app is automated or its text is shared.
The word routing suits text only: it would also catch 5 of 64 tuning and noise screens.

## Reproduce

```bash
P=internal/extraction-probe
python3 $P/withdrawal/gen_withdrawal.py $W
mkdir -p $W/src && git archive main SnapLedger/Services | tar -x -C $W/src && $P/build.sh $W/src $W/current
$P/withdrawal/run.sh $W/current/probe $W/holdout $W/holdout-main.jsonl
python3 $P/withdrawal/score_withdrawal.py $W/holdout $W/holdout-main.jsonl --detail
```

For the prototype, copy the Swift file into `$W/src/SnapLedger/Services/` and, in `extract(from:)` after `today`, add
`if BankNoticeRules.isBankNotice(text) { return try await extractBankNotice(from: text, today: today) }`.
Notices print fixed December 2026 dates, so later runs may step the year. The committed records re-score without the model.
