#!/bin/sh
# Fails when ohmen would read code from anywhere but this folder and the
# libraries it takes from GitHub (orm, codec, fetch and mcp, each at the
# commit in olang.lock): any other lock entry that isn't a path under
# vendor/, or a module a run loads from anywhere else (another shelf
# library, one checked out beside it).
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd -P)"
OLANG="${OLANG:-olang}"
SHELF="${OLANG_HOME:-$HOME/.olang}/shelf"

# each dependency's source: vendor/<name>, or one of the four from its repository
outside_lock=$(awk '
    /^\[package\..*\.source\]$/ { name = $0; sub(/^\[package\./, "", name); sub(/\.source\]$/, "", name); order[++n] = name; next }
    /^\[/ { name = ""; next }
    name != "" && /^(path|github|rev) = / { split($0, part, " = "); gsub(/"/, "", part[2]); source[name, part[1]] = part[2] }
    END {
        for (i = 1; i <= n; i++) {
            name = order[i]
            if (source[name, "path"] ~ /^vendor\/[a-z0-9_-]+$/) continue
            if (name ~ /^(orm|codec|fetch|mcp)$/ && source[name, "github"] == "open-lang/" name && length(source[name, "rev"]) == 40) continue
            print name
        }
    }' olang.lock)
if [ -n "$outside_lock" ]; then
    echo "self_contained: olang.lock takes these from outside vendor/:" >&2
    echo "$outside_lock" >&2
    exit 1
fi

# the run opens a store: one of its own, never yours. main.ol loads the
# dashboard only to draw it, so tui/app.ol is run by itself
SCRATCH_HOME="$(mktemp -d)"
trap 'rm -rf "$SCRATCH_HOME"' EXIT
loaded=$({ OHMEN_HOME="$SCRATCH_HOME" "$OLANG" run --trace main.ol --version; OHMEN_HOME="$SCRATCH_HOME" "$OLANG" run --trace main.ol mcp help; OHMEN_HOME="$SCRATCH_HOME" "$OLANG" run --trace tui/app.ol; } 2>&1 >/dev/null | grep ' use ' | sed -E 's/^.*: (.*) \([^)]*\)$/\1/')
if [ -z "$loaded" ]; then
    echo "self_contained: the trace named no modules; olang's --trace output may have changed" >&2
    exit 1
fi
outside=$(echo "$loaded" | grep -v "^$ROOT/" | grep -vE "^$SHELF/(orm|codec|fetch|mcp)/" || true)
if [ -n "$outside" ]; then
    echo "self_contained: modules loaded from outside $ROOT:" >&2
    echo "$outside" | sort -u >&2
    exit 1
fi
echo "self_contained: $(echo "$loaded" | sort -u | wc -l | tr -d ' ') modules, all under this folder or the four libraries'"
