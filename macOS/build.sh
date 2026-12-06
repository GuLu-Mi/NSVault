#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 catalog/check_editions.py
bundle="${NSVAULT_MAC_APP:-NS Vault.app}"
media=.
if [[ ! -d catalog/art || ! -d catalog/fan-art ]]; then
  bash macOS/prepare-covers.sh
  media=.build/covers
fi
app="$bundle/Contents"
bash macOS/prepare-sparkle.sh
mkdir -p "$app/MacOS" "$app/Resources" "$app/Frameworks"
wear="$app/Resources/WearWeb"
mkdir -p "$wear/models"
cp macOS/wear/*.html macOS/wear/*.js "$wear/"
cp windows/public/models/*.glb "$wear/models/"
windows/node_modules/.bin/esbuild windows/src/viewer.js --bundle --minify --format=iife --global-name=AndroidViewer --outfile="$wear/viewer.js"
ditto .build/sparkle/Sparkle.framework "$app/Frameworks/Sparkle.framework"
cp .build/sparkle/LICENSE "$app/Resources/Sparkle-LICENSE.txt"
xcrun swiftc -swift-version 5 -target arm64-apple-macos13.0 -O -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -module-cache-path "${TMPDIR:-/tmp}/nsvault-swift-cache" macOS/*.swift -o "$app/MacOS/NSVault"
if [[ -d assets/sounds ]]; then ditto assets/sounds "$app/Resources/Sounds"; fi
cp "$media"/assets/*.webp "$app/Resources/"
if [[ "$media" != . ]]; then
  for override in assets/*.webp; do [[ ! -f "$override" ]] || cp "$override" "$app/Resources/"; done
fi
cp macOS/NSVault.icns "$app/Resources/CartridgeShelf.icns"
mkdir -p "$app/Resources/Catalog"
cp catalog/featured-covers.json catalog/physical-editions.json catalog/release-dates.json catalog/games.json catalog/fan-titles.json catalog/green-pcb.json "$app/Resources/Catalog/"
python3 tools/package-covers.py
cp .build/packaged-covers/aliases.json .build/packaged-covers/content-bounds.json "$app/Resources/Catalog/"
for folder in art fan-art; do
  mkdir -p "$app/Resources/Catalog/$folder"
  rsync -a --delete ".build/packaged-covers/$folder/" "$app/Resources/Catalog/$folder/"
  chmod -R a+rX "$app/Resources/Catalog/$folder"
done
for locale in macOS/*.lproj; do ditto "$locale" "$app/Resources/${locale##*/}"; done
cp sync/vendor/github.com/skip2/go-qrcode/LICENSE "$app/Resources/QR-LICENSE.txt"
mkdir -p "$app/Helpers"
python3 sync/build.py macos "$app/Helpers/vault-sync"
codesign --force --sign - "$app/Helpers/vault-sync"
cp macOS/Info.plist "$app/Info.plist"
codesign --force --sign - "$bundle"
touch "$bundle"
