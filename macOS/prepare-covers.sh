#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=.build/covers
mkdir -p "$dest"
archive="$dest/NSVault-Covers-1.tar"
checksum=c1aa686806dffee65189332688f61122a15adca89a84ee1f49a6b90bc1079073
if ! echo "$checksum  $archive" | shasum -a 256 -c - >/dev/null 2>&1; then
  curl --fail --location --retry 2 -o "$archive" https://github.com/GuLu-Mi/NSVault/releases/download/v0.1.0/NSVault-Covers-1.tar
fi
echo "$checksum  $archive" | shasum -a 256 -c -
tar -xf "$archive" -C "$dest"
