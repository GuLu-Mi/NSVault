#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=.build/covers
mkdir -p "$dest"
archive="$dest/NSVault-Covers-0.4.0.tar"
checksum=a55ec6eb7c721e919a4548504ebe33cc4030bce641f48d5fe6f9c6429835ecf6
check=(shasum -a 256)
if command -v sha256sum >/dev/null; then check=(sha256sum); fi
if ! echo "$checksum  $archive" | "${check[@]}" -c - >/dev/null 2>&1; then
  curl --fail --location --retry 2 -o "$archive" https://github.com/GuLu-Mi/NSVault/releases/download/v0.4.0/NSVault-Covers-0.4.0.tar
fi
echo "$checksum  $archive" | "${check[@]}" -c -
tar -xf "$archive" -C "$dest"
