#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="NS Vault.app"
if [[ ! -f catalog/games.json ]]; then bundle="NS Vault Community.app"; fi
app="$bundle/Contents"
bash macOS/prepare-sparkle.sh
mkdir -p "$app/MacOS" "$app/Resources" "$app/Frameworks"
ditto .build/sparkle/Sparkle.framework "$app/Frameworks/Sparkle.framework"
cp .build/sparkle/LICENSE "$app/Resources/Sparkle-LICENSE.txt"
xcrun swiftc -swift-version 5 -target arm64-apple-macos13.0 -O -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -module-cache-path "${TMPDIR:-/tmp}/nsvault-swift-cache" macOS/*.swift -o "$app/MacOS/NSVault"
if [[ -f catalog/games.json ]]; then
  ditto assets/sounds "$app/Resources/Sounds"
  cp assets/*.webp "$app/Resources/"
  cp macOS/NSVault.icns "$app/Resources/CartridgeShelf.icns"
  if [[ -f "$app/Resources/NSVault.icns" ]]; then
    rm "$app/Resources/NSVault.icns"
  fi
  mkdir -p "$app/Resources/Catalog"
  cp catalog/games.json catalog/fan-titles.json catalog/content-bounds.json "$app/Resources/Catalog/"
  ditto catalog/fan-art "$app/Resources/Catalog/fan-art"
  ditto catalog/art "$app/Resources/Catalog/art"
fi
for locale in macOS/*.lproj; do ditto "$locale" "$app/Resources/${locale##*/}"; done
cp macOS/Info.plist "$app/Info.plist"
if [[ "$bundle" == "NS Vault Community.app" ]]; then
  plutil -replace CFBundleIdentifier -string org.gulumi.nsvault.community "$app/Info.plist"
  plutil -replace SUFeedURL -string https://raw.githubusercontent.com/GuLu-Mi/NSVault/main/updates/community.xml "$app/Info.plist"
  plutil -remove CFBundleIconFile "$app/Info.plist"
fi
codesign --force --sign - "$bundle"
touch "$bundle"
