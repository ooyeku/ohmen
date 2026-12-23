#!/bin/sh
# Prints the Homebrew formula for a release, with the checksums from the
# SHA256SUMS published beside its archives.
#
#     tools/homebrew_formula.sh 0.3.2 SHA256SUMS > Formula/ohmen.rb
#
# The formula goes in the ooyeku/homebrew-olang tap, beside olang's, once
# the release is published. Change it here, not in the tap: the next
# release writes over the tap's copy.
set -e
VERSION="$1"
SUMS="$2"
if [ -z "$VERSION" ] || [ ! -f "$SUMS" ]; then echo "homebrew_formula: tools/homebrew_formula.sh <version> <SHA256SUMS>" >&2; exit 1; fi

sum_of() {
    sum=$(awk -v name="ohmen-$VERSION-$1.tar.gz" '$2 == name { print $1 }' "$SUMS")
    if [ "${#sum}" != 64 ]; then echo "homebrew_formula: $SUMS has no checksum for ohmen-$VERSION-$1.tar.gz" >&2; exit 1; fi
    echo "$sum"
}
MACOS=$(sum_of macos-arm64)
LINUX=$(sum_of linux-x64)

cat <<FORMULA
# Made by tools/homebrew_formula.sh in ooyeku/ohmen. Change it there: the
# next release writes over this copy.
class Ohmen < Formula
  desc "Terminal dashboard for news, markets, notes and to-dos"
  homepage "https://github.com/ooyeku/ohmen"
  version "$VERSION"
  license "MIT"

  on_macos do
    depends_on arch: :arm64
    url "https://github.com/ooyeku/ohmen/releases/download/v#{version}/ohmen-#{version}-macos-arm64.tar.gz"
    sha256 "$MACOS"
  end

  on_linux do
    depends_on arch: :x86_64
    url "https://github.com/ooyeku/ohmen/releases/download/v#{version}/ohmen-#{version}-linux-x64.tar.gz"
    sha256 "$LINUX"
  end

  def install
    bin.install "ohmen"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/ohmen version")
  end
end
FORMULA
