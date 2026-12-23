#!/bin/sh
# Prints a version's part of CHANGELOG.md, for its release on GitHub.
#
#     tools/release_notes.sh 0.3.2
#
# Fails when olang.toml, VERSION or CHANGELOG.md doesn't have that
# version, so a tag can't release one that isn't ready.
set -e
cd "$(dirname "$0")/.."
WANTED="$1"
if [ -z "$WANTED" ]; then echo "release_notes: which version? tools/release_notes.sh 0.3.2" >&2; exit 1; fi
IN_TOML=$(sed -n 's/^version = "\(.*\)"$/\1/p' olang.toml | head -1)
IN_FILE=$(cat VERSION)
if [ "$IN_TOML" != "$WANTED" ] || [ "$IN_FILE" != "$WANTED" ]; then
    echo "release_notes: asked for $WANTED, but olang.toml has $IN_TOML and VERSION has $IN_FILE" >&2
    exit 1
fi
notes=$(awk -v wanted="$WANTED" '/^## / { inside = ($2 == wanted); next } inside' CHANGELOG.md)
if [ -z "$notes" ]; then
    echo "release_notes: CHANGELOG.md has nothing under ## $WANTED" >&2
    exit 1
fi
echo "$notes"
echo
echo "The Linux archive is a preview. See the README for installing either one, or for running from source."
