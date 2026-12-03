#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
cache=.build/sparkle
mkdir -p "$cache"
archive="$cache/archive.tar.xz"
checksum=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
if ! echo "$checksum  $archive" | shasum -a 256 -c - >/dev/null 2>&1; then
  curl --fail --location --retry 2 -o "$archive" https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz
fi
echo "$checksum  $archive" | shasum -a 256 -c -
tar -xf "$archive" -C "$cache"
