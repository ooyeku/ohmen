#!/bin/sh
# What has to pass before a change is done.
set -e
cd "$(dirname "$0")/.."
OLANG="${OLANG:-olang}"
# Heddle is the copy in vendor/, orm the commit in olang.lock, and nothing else is loaded
OLANG="$OLANG" tools/self_contained.sh
"$OLANG" check .
"$OLANG" test
# what a key costs, against tools/turn_bench_baseline.json
"$OLANG" tools/turn_bench.ol
if [ -f bench/baseline.json ]; then otc bench --against bench/baseline.json --fail-on-regress; fi
