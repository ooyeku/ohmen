#!/bin/sh
# Package ohmen as one archive for this machine's platform:
#
#     tools/dist.sh        # makes dist/ohmen-<version>-<os>-<arch>.tar.gz
#
# The archive holds `ohmen`, one executable that carries the olang
# runtime, ohmen and Heddle (`olang build --app`), so it runs where olang
# isn't installed. It is built for the platform it is built on: run this
# on each platform you want an archive for. Before packaging, it checks
# the archive by unpacking it in a temporary folder and running it there
# with olang off PATH.
set -e
cd "$(dirname "$0")/.."
OLANG="${OLANG:-olang}"
VERSION=$(sed -n 's/^version = "\(.*\)"$/\1/p' olang.toml | head -1)
OS=$(uname -s | tr '[:upper:]' '[:lower:]' | sed 's/darwin/macos/')
ARCH=$(uname -m | sed 's/aarch64/arm64/; s/x86_64/x64/')
NAME="ohmen-$VERSION-$OS-$ARCH"

tools/self_contained.sh
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/$NAME"
"$OLANG" build --app main.ol -o "$WORK/$NAME/ohmen"
cp README.md "$WORK/$NAME/"
for file in LICENSE LICENSE.md COPYING; do
    if [ -f "$file" ]; then cp "$file" "$WORK/$NAME/"; fi
done
mkdir -p dist
tar -czf "dist/$NAME.tar.gz" -C "$WORK" "$NAME"

# the archive, unpacked somewhere else, with no olang to find
mkdir -p "$WORK/check/home"
tar -xzf "dist/$NAME.tar.gz" -C "$WORK/check"
answer=$(cd "$WORK/check" && env -i HOME="$WORK/check/home" PATH=/usr/bin:/bin OLANG_HOME="$WORK/check/olang" "./$NAME/ohmen" version)
if [ "$answer" != "ohmen $VERSION" ]; then
    echo "dist: the unpacked archive answered '$answer', not 'ohmen $VERSION'" >&2
    rm -f "dist/$NAME.tar.gz"
    exit 1
fi
echo "dist/$NAME.tar.gz ($(du -h "dist/$NAME.tar.gz" | cut -f1 | tr -d ' ')), checked: it runs with olang off PATH"
