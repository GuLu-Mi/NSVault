#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
minimum=17.0
sdks=(iphoneos iphonesimulator)
if [[ $# -eq 1 ]]; then
  sdks=("$1")
elif [[ $# -ne 0 ]]; then
  echo "Usage: $0 [iphoneos|iphonesimulator]" >&2
  exit 2
fi

command -v xcrun >/dev/null || { echo "Xcode and its iOS SDKs are required" >&2; exit 1; }
go version
for sdk in "${sdks[@]}"; do
  case "$sdk" in
    iphoneos) target="arm64-apple-ios$minimum" ;;
    iphonesimulator) target="arm64-apple-ios$minimum-simulator" ;;
    *) echo "Unsupported iOS SDK: $sdk" >&2; exit 2 ;;
  esac
  clang="$(xcrun --sdk "$sdk" --find clang)"
  sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
  echo "$sdk: $(xcrun --sdk "$sdk" --show-sdk-version) ($target)"
  dest="$root/.build/ios/$sdk"
  mkdir -p "$dest"
  temp="$(mktemp -d "$dest/.sync.XXXXXXXX")"
  trap 'rm -rf "$temp"' EXIT
  flags="-target $target -isysroot \"$sysroot\""
  (
    cd "$root/sync"
    GOOS=ios GOARCH=arm64 CGO_ENABLED=1 CC="$clang" \
      CGO_CFLAGS="$flags" CGO_LDFLAGS="$flags" \
      go build -trimpath -mod=vendor -buildmode=c-archive -o "$temp/libVaultSync.a" .
  )
  [[ "$(xcrun lipo -archs "$temp/libVaultSync.a")" == arm64 ]]
  for symbol in VaultSyncStart VaultSyncRequest VaultSyncStop VaultWebStart VaultWebFile VaultWebStop VaultFree; do
    grep -q " $symbol(" "$temp/libVaultSync.h"
  done
  mv "$temp/libVaultSync.a" "$temp/libVaultSync.h" "$dest/"
  rmdir "$temp"
  trap - EXIT
done
