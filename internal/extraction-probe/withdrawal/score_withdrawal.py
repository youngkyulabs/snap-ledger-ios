#!/usr/bin/env python3
"""Usage: python3 score_withdrawal.py <corpus> <records.jsonl> [--detail]   (gates: README.md)"""
import collections
import json
import re
import sys

corpus, path = sys.argv[1], sys.argv[2]
truth = {t["id"]: t for t in json.load(open(f"{corpus}/truth.json", encoding="utf-8"))}
records = [json.loads(line) for line in open(path, encoding="utf-8") if line.strip()]


def norm(s):
    return re.sub(r"[\s·()\-]", "", s or "").lower()


def named(want, entry):
    got = norm(entry["m"])
    return bool(got) and any(norm(n) in got or got in norm(n) for n in want["names"])


total = collections.defaultdict(collections.Counter)
cases = collections.defaultdict(collections.Counter)
for r in records:
    t, c, es = truth[r["id"]], total[r["cat"]], r["entries"]
    c["runs"] += 1
    c["gated"] += r["gated"]
    c["error"] += bool(r.get("error"))
    c["entry"] += bool(es)
    want, note = t["want"], "none"
    if es:
        note = "; ".join(f'{e["m"] or "(no name)"}{" - " + e["i"] if e["i"] else ""} {e["a"]} {e["d"] or "(no date)"}' for e in es)
    if r.get("error"):
        note = "ERR " + r["error"][:80]
    if want:
        one = len(es) == 1 and not es[0]["i"]
        amount = one and int(es[0]["a"]) == want["a"]
        ok = amount and named(want, es[0])
        c["amount"] += amount
        c["ok"] += ok
        if want["d"]:
            c["dated"] += 1
            c["date"] += len(es) == 1 and es[0]["d"] == want["d"]
        else:
            c["undated"] += 1
            c["invented"] += any(e["d"] for e in es)
        good = ok
    else:
        good = not es and not r.get("error")
    cases[r["id"]][("ok   " if good else "WRONG") + " " + note] += 1

for cat in "WDNC":
    c = total[cat]
    n = c["runs"]
    if not n:
        continue
    line = f'{cat} runs {n} gated {c["gated"]} error {c["error"]} | entry {c["entry"]}/{n} = {c["entry"] / n:.0%}'
    if cat in "WC":
        line += f' | amount {c["amount"]}/{n} | amount+name {c["ok"]}/{n} = {c["ok"] / n:.0%}'
        if c["dated"]:
            line += f' | date {c["date"]}/{c["dated"]} = {c["date"] / c["dated"]:.0%}'
        if c["undated"]:
            line += f' | date invented {c["invented"]}/{c["undated"]}'
    print(line)
if "--detail" in sys.argv:
    for cid in cases:
        for note, k in cases[cid].most_common():
            print(cid, f"{k}x", note)
