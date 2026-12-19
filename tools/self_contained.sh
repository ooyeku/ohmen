#!/bin/sh
# Fails when ohmen would read code from outside this folder: a lock entry
# that isn't a path under vendor/, or a module a run loads from anywhere
# else (a shelf, a library checked out beside it).
set -e
cd "$(dirname "$0")/.."
ROOT="$(pwd -P)"
OLANG="${OLANG:-olang}"

outside_lock=$(grep -E '^(kind|path) = ' olang.lock | grep -vE '^kind = "path"$|^path = "vendor/[a-z0-9_-]+"$' || true)
if [ -n "$outside_lock" ]; then
    echo "self_contained: olang.lock names a dependency outside vendor/:" >&2
    echo "$outside_lock" >&2
    exit 1
fi

# the run opens a store: one of its own, never yours
SCRATCH_HOME="$(mktemp -d)"
trap 'rm -rf "$SCRATCH_HOME"' EXIT
loaded=$(OHMEN_HOME="$SCRATCH_HOME" "$OLANG" run --trace main.ol --version 2>&1 >/dev/null | grep ' use ' | sed -E 's/^.*: (.*) \([^)]*\)$/\1/')
if [ -z "$loaded" ]; then
    echo "self_contained: the trace named no modules; olang's --trace output may have changed" >&2
    exit 1
fi
outside=$(echo "$loaded" | grep -v "^$ROOT/" || true)
if [ -n "$outside" ]; then
    echo "self_contained: modules loaded from outside $ROOT:" >&2
    echo "$outside" | sort -u >&2
    exit 1
fi
echo "self_contained: $(echo "$loaded" | sort -u | wc -l | tr -d ' ') modules, all under this folder"
