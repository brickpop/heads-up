#!/usr/bin/env bash
# Installs just on a GitHub-hosted runner (macOS or Linux, both Apple silicon / arm64): a pinned
# release, checked against its SHA-256 before it runs, then put on PATH for the next steps. Brew's
# or apt's just would be whatever version they have that day, and the justfile needs a recent one.
#
# To update: take the new version's lines for the two archives below from that release's
# SHA256SUMS, and check each against a download of your own.
set -euo pipefail

version=1.59.0
case "$(uname -s)-$(uname -m)" in
Darwin-arm64)
    target=aarch64-apple-darwin
    sha256=6574cea774ed4cae12e24b6aa11857de33e80dab4667cf628fd5840df96a2a9d
    ;;
Linux-aarch64)
    target=aarch64-unknown-linux-musl
    sha256=23871b1702bfd550fb5f901778fd4290ecf2ee034a45a889fbe96d89b188086d
    ;;
*)
    echo "install-just: this is for macOS or Linux on arm64, not $(uname -s)-$(uname -m)" >&2
    exit 1
    ;;
esac
archive="just-$version-$target.tar.gz"

dir="${RUNNER_TEMP:?}/just-$version"
mkdir -p "$dir"
curl -fsSL --proto '=https' -o "$dir/$archive" "https://github.com/casey/just/releases/download/$version/$archive"
echo "$sha256  $dir/$archive" | shasum -a 256 -c -
tar -xzf "$dir/$archive" -C "$dir" just
"$dir/just" --version
echo "$dir" >>"${GITHUB_PATH:?}"
