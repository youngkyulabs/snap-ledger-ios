# Bank withdrawal notices

Question: can the notification automation (1.6) also take bank withdrawal notices, so that automatic debits reach
review without a separate recurring-expense feature?

`gen_withdrawal.py <out>` writes `dev` (to look at and tune on), `holdout` (judged once, after any rule change) and
`edge` (wordings the shipped rules treat differently from the prototype; tuned on, so no evidence of accuracy).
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

The prototype (`ExtractionService+BankNotice.swift` here at commit 5d8751b): text with a deposit/withdrawal word and no card approval word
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

## Shipped code, 2026-12-26

The app version (`BankNoticeRules`, `ExtractionService+BankNotice` in `SnapLedger/Services`) reads the amount in code,
hides a "다음 출금 예정일" from the model, and routes or drops fewer texts than the prototype: orders and shop
bank-transfer confirmations, several notices at once and text over 300 characters keep the card path, and a source
account, a fraud warning or a check card no longer drops a payment.

| | dev | holdout | edge |
|---|---|---|---|
| W amount and name | 36/36 | 33/36 (92%) | 18/18 |
| W printed date | 24/24 | 30/30 | 6/6 |
| D entries | 0/18 | 0/18 | 0/6 |
| N entries | 0/24 | 6/24 (25%) | 0/6 |
| C correct | 9/12 | 12/12 | 6/6 |

The same three holdout notices fail. A first version counted the end of an account number printed before the balance
as a second amount and sent five notices to the card path; the re-run caught it, so this holdout has now been seen twice
and only new, real notices can judge the feature again.

A code review then found spending that the word rules dropped or misdated: savings accounts as the source, "다음 출금
예정:", "도착 예정", "누적금액", "카드결제출금", one amount in two notices, "2026-12-20" and "3/12회차". Those wordings are now
unit tests. All three sets were re-run on the fixed code with the same scores, and the records are from that run. A payee
the notice does not print is now left empty, so "영어나라학원" comes back as the bank's name instead of "영어나학원".

## Reproduce

```bash
P=internal/extraction-probe
python3 $P/withdrawal/gen_withdrawal.py $W
$P/build.sh . $W/current
$P/withdrawal/run.sh $W/current/probe $W/holdout $W/holdout.jsonl
python3 $P/withdrawal/score_withdrawal.py $W/holdout $W/holdout.jsonl --detail
```

For the main and prototype columns, use the probe as committed in 5d8751b, whose README gives the steps.
Notices print fixed December 2026 dates, so later runs may step the year. The committed records re-score without the model.
