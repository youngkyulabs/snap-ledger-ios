#!/bin/bash
# Usage: run.sh <probe> <corpus> <out.jsonl>   Three runs of condition X, side by side.
set -euo pipefail
pids=()
for i in 1 2 3; do
    # Each run gets its own corpus copy, since the probe writes the source texts into it.
    rm -rf "$3.corpus$i" && cp -R "$2" "$3.corpus$i"
    "$1" "$3.corpus$i" "$3.part$i" 1 X > "$3.log$i" 2>&1 &
    pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
cat "$3".part[123] > "$3"
