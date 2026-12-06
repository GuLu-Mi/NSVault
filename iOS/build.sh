#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
sdk=${1:-iphoneos}
case "$sdk" in
  iphoneos) suffix= ;;
  iphonesimulator) suffix=-simulator ;;
  *) echo "Usage: bash iOS/build.sh [iphoneos|iphonesimulator]" >&2; exit 2 ;;
esac
build="${NSVAULT_IOS_BUILD_DIR:-$root/.build/ios/$sdk}"
bundle="$build/Payload/NS Vault.app"
generated="$root/android/build/generated/vaultAssets"
mkdir -p "$bundle/Web" "$build/cache"
cd "$root"
if [[ ! -f assets/catalog-shell1.webp && ! -f .build/covers/assets/catalog-shell1.webp ]]; then
  bash macOS/prepare-covers.sh
fi
python3 android/tools/assets.py
# Reuse the mobile catalog with its original offline artwork.
rsync -a --delete "$generated/" "$bundle/Web/"
cp android/src/main/assets/* "$bundle/Web/"
if [[ -n "${NSVAULT_IOS_WEB_OVERLAY:-}" ]]; then
  rsync -a "$NSVAULT_IOS_WEB_OVERLAY/" "$bundle/Web/"
fi
node - "$bundle/Web" <<'JS'
const fs = require('node:fs');
const path = require('node:path');
const esbuild = require('./windows/node_modules/esbuild');
const web = process.argv[2];
const app = path.join(web, 'app.js');
const [{text: main}] = esbuild.buildSync({
  entryPoints: [app], bundle: true, format: 'esm', minify: true, write: false,
  external: ['./update.js']
}).outputFiles;
fs.writeFileSync(app, main);
const file = path.join(web, 'calendar.html');
const html = fs.readFileSync(file, 'utf8');
const script = /<script type="module">([\s\S]*?)<\/script>/;
const contents = html.match(script)?.[1];
if (!contents) throw new Error('Missing release timeline script');
const [{text: bundled}] = esbuild.buildSync({
  stdin: {contents, resolveDir: 'android/src/main/assets'},
  bundle: true, format: 'esm', minify: true, write: false
}).outputFiles;
const style = fs.readFileSync('android/src/main/assets/appearance.css', 'utf8');
fs.writeFileSync(file, html.replace(script, () => '<script type="module">' + bundled.replace(/<\/script/gi, '<\\/script') + '</script>')
  .replace('<link rel="stylesheet" href="appearance.css">', () => '<style>' + style + '</style>'));
JS
cp iOS/bridge.js "$bundle/Web/ios-bridge.js"
cp iOS/update.js "$bundle/Web/update.js"
cp iOS/Info.plist "$bundle/"
python3 - "$bundle" "$sdk" <<'PY'
import plistlib
import sys
from pathlib import Path
from PIL import Image
bundle=Path(sys.argv[1])
plist=bundle/'Info.plist'
info=plistlib.loads(plist.read_bytes())
info['CFBundleSupportedPlatforms']=['iPhoneOS' if sys.argv[2]=='iphoneos' else 'iPhoneSimulator']
info['DTPlatformName']=sys.argv[2]
plist.write_bytes(plistlib.dumps(info,fmt=plistlib.FMT_BINARY))
with Image.open('android/src/main/res/drawable-nodpi/vault.png') as icon:
    for name, size in [('Icon60@2x',120),('Icon60@3x',180),('Icon76@2x',152),('Icon83.5@2x',167)]:
        icon.convert('RGB').resize((size,size),Image.Resampling.LANCZOS).save(bundle/(name+'.png'))
PY
target="arm64-apple-ios18.0$suffix"
sdkpath=$(xcrun --sdk "$sdk" --show-sdk-path)
clang=$(xcrun --sdk "$sdk" --find clang)
export GOCACHE="$root/.build/ios/go-cache"
(cd sync && GOOS=ios GOARCH=arm64 CGO_ENABLED=1 CC="$clang -target $target -isysroot $sdkpath" go build -mod=vendor -trimpath -buildmode=c-archive -ldflags='-s -w' -o "$build/vault.a" .)
xcrun --sdk "$sdk" swiftc -parse-as-library -O -target "$target" -sdk "$sdkpath" -module-cache-path "$build/cache" -import-objc-header iOS/VaultBridge.h iOS/App.swift "$build/vault.a" -framework Security -framework CoreFoundation -framework UIKit -framework WebKit -framework UniformTypeIdentifiers -framework SystemConfiguration -lresolv -o "$bundle/NSVault"
if [[ "$sdk" == iphonesimulator ]]; then
  codesign --force --sign - "$bundle"
else
  # Distribute the same unsigned device build for iPhone and iPad.
  if codesign --display "$bundle/NSVault" >/dev/null 2>&1; then
    codesign --remove-signature "$bundle/NSVault"
  fi
  mkdir -p "$root/iOS/releases"
  version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$bundle/Info.plist")
  archive="${NSVAULT_IOS_ARCHIVE:-$root/iOS/releases/NSVault-iOS-$version-arm64.ipa}"
  mkdir -p "$(dirname "$archive")"
  (cd "$build" && /usr/bin/ditto -c -k --keepParent --norsrc --noextattr Payload "$archive.tmp")
  mv "$archive.tmp" "$archive"
  echo "$archive"
fi
