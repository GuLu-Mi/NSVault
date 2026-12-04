#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=.build/covers
mkdir -p "$dest"
archive="$dest/NSVault-Covers-2.tar"
checksum=61be07cb5fbdbd9b94408812a138c6dca483916ef9784197e220b04463b44a4e
check=(shasum -a 256)
if command -v sha256sum >/dev/null; then check=(sha256sum); fi
if ! echo "$checksum  $archive" | "${check[@]}" -c - >/dev/null 2>&1; then
  curl --fail --location --retry 2 -o "$archive" https://github.com/GuLu-Mi/NSVault/releases/download/v0.2.0/NSVault-Covers-2.tar
fi
echo "$checksum  $archive" | "${check[@]}" -c -
tar -xf "$archive" -C "$dest"
