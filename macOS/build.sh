#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="NS Vault.app"
media=.
if [[ ! -d catalog/art || ! -d catalog/fan-art ]]; then
  bash macOS/prepare-covers.sh
  media=.build/covers
fi
app="$bundle/Contents"
bash macOS/prepare-sparkle.sh
mkdir -p "$app/MacOS" "$app/Resources" "$app/Frameworks"
ditto .build/sparkle/Sparkle.framework "$app/Frameworks/Sparkle.framework"
cp .build/sparkle/LICENSE "$app/Resources/Sparkle-LICENSE.txt"
xcrun swiftc -swift-version 5 -target arm64-apple-macos13.0 -O -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -module-cache-path "${TMPDIR:-/tmp}/nsvault-swift-cache" macOS/*.swift -o "$app/MacOS/NSVault"
if [[ -d assets/sounds ]]; then ditto assets/sounds "$app/Resources/Sounds"; fi
cp "$media"/assets/*.webp "$app/Resources/"
cp macOS/NSVault.icns "$app/Resources/CartridgeShelf.icns"
mkdir -p "$app/Resources/Catalog"
cp catalog/featured-covers.json catalog/physical-editions.json catalog/release-dates.json catalog/games.json catalog/fan-titles.json catalog/content-bounds.json "$app/Resources/Catalog/"
ditto "$media/catalog/fan-art" "$app/Resources/Catalog/fan-art"
ditto "$media/catalog/art" "$app/Resources/Catalog/art"
if [[ "$media" != . && -d catalog/art ]]; then
  ditto catalog/art "$app/Resources/Catalog/art"
fi
for locale in macOS/*.lproj; do ditto "$locale" "$app/Resources/${locale##*/}"; done
cp macOS/Info.plist "$app/Info.plist"
codesign --force --sign - "$bundle"
touch "$bundle"
