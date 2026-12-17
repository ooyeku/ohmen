#!/bin/sh
# Copy Heddle at one commit into vendor/heddle, then check ohmen on it.
#
#     tools/vendor_heddle.sh <heddle checkout> <commit>
#
# Only what ohmen builds and runs on is copied: index.ol, test.ol (the
# test driver ohmen's tests use), lib/, olang.toml and olang.lock, and
# the license.
set -e
if [ $# -ne 2 ]; then
    echo "usage: tools/vendor_heddle.sh <heddle checkout> <commit>" >&2
    exit 2
fi
HEDDLE="$1"
COMMIT=$(git -C "$HEDDLE" rev-parse --verify "$2^{commit}")
cd "$(dirname "$0")/.."
TARGET=vendor/heddle
rm -rf "$TARGET"
mkdir -p "$TARGET"
git -C "$HEDDLE" archive "$COMMIT" index.ol test.ol lib olang.toml olang.lock | tar -x -C "$TARGET"
for file in $(git -C "$HEDDLE" ls-tree --name-only "$COMMIT" | grep -E '^(LICENSE|COPYING)'); do
    git -C "$HEDDLE" show "$COMMIT:$file" > "$TARGET/$file"
done
SHORT=$(echo "$COMMIT" | cut -c1-7)
sed -i.bak -E "s/^# Heddle copied in at [0-9a-f]+:/# Heddle copied in at $SHORT:/" olang.toml && rm olang.toml.bak
sed -i.bak -E "s/^Commit: [0-9a-f]+$/Commit: $COMMIT/" vendor/README.md && rm vendor/README.md.bak
otc install
tools/verify.sh
echo "vendor/heddle is Heddle $SHORT. Commit it with olang.toml, olang.lock and vendor/README.md."
