#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=.build/covers
mkdir -p "$dest"
archive="$dest/NSVault-Covers-0.5.0.tar"
checksum=4bd630d480325939be1d1e98b4d83ae6974650e7f1aa0326e77888b954b5c94a
check=(shasum -a 256)
if command -v sha256sum >/dev/null; then check=(sha256sum); fi
if ! echo "$checksum  $archive" | "${check[@]}" -c - >/dev/null 2>&1; then
  curl --fail --location --retry 2 -o "$archive" https://github.com/GuLu-Mi/NSVault/releases/download/v0.5.0/NSVault-Covers-0.5.0.tar
fi
echo "$checksum  $archive" | "${check[@]}" -c -
tar -xf "$archive" -C "$dest"
