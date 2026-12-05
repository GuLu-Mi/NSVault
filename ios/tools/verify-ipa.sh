#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

if [[ $# != 2 || "$1" != --unsigned || "$2" != *.ipa ]]; then
  echo "Usage: $0 --unsigned path/to/output.ipa" >&2
  exit 2
fi

ipa="$(cd "$(dirname "$2")" && pwd -P)/${2##*/}"
unzip -tq "$ipa"
staging=$(mktemp -d "${TMPDIR:-/tmp}/nsvault-verify.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT

# Validate member names before extraction. ditto retains the executable mode.
python3 - "$ipa" <<'PY'
import stat
import sys
from zipfile import ZipFile

with ZipFile(sys.argv[1]) as archive:
    seen = set()
    for entry in archive.infolist():
        path = entry.filename.rstrip('/')
        if (path != 'Payload' and path != 'Payload/NSVault.app'
                and not path.startswith('Payload/NSVault.app/')):
            raise SystemExit(f'Unexpected IPA member: {entry.filename!r}')
        if ('\\' in path or any(part in ('', '.', '..') for part in path.split('/'))
                or path.casefold() in seen):
            raise SystemExit(f'Invalid or duplicate IPA member: {entry.filename!r}')
        seen.add(path.casefold())
        mode = stat.S_IFMT(entry.external_attr >> 16)
        expected = stat.S_IFDIR if entry.is_dir() else stat.S_IFREG
        if mode not in (0, expected):
            raise SystemExit(f'Unexpected IPA member type: {entry.filename!r}')
PY

ditto -x -k "$ipa" "$staging"
app="$staging/Payload/NSVault.app"
plist="$app/Info.plist"
plutil -lint "$plist"
python3 - "$app" <<'PY'
import hashlib
import json
import plistlib
import re
import sys
from pathlib import Path

app = Path(sys.argv[1])
with (app / 'Info.plist').open('rb') as stream:
    info = plistlib.load(stream)

expected = {
    'CFBundlePackageType': 'APPL',
    'CFBundleSupportedPlatforms': ['iPhoneOS'],
    'CFBundleExecutable': 'NSVault',
    'MinimumOSVersion': '17.0',
}
for key, value in expected.items():
    if info.get(key) != value:
        raise SystemExit(f'Unexpected {key}: {info.get(key)!r}, expected {value!r}')

for key, pattern in {
    'CFBundleIdentifier': r'[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+',
    'CFBundleShortVersionString': r'[0-9]+\.[0-9]+\.[0-9]+',
    'CFBundleVersion': r'[0-9]+(?:\.[0-9]+){0,2}',
}.items():
    value = info.get(key)
    if not isinstance(value, str) or not re.fullmatch(pattern, value):
        raise SystemExit(f'Missing or invalid {key}: {value!r}')
    print(f'{key}={value}')

if any((app / name).exists() for name in ('_CodeSignature', 'embedded.mobileprovision')):
    raise SystemExit('Unsigned IPA contains an app signature or provisioning profile')

web = app / 'Web'
manifest = json.loads((web / 'manifest.json').read_text(encoding='utf-8'))['files']
required = {'index.html', 'calendar.html', 'probe.html', 'releases.json', 'locales.json',
            'models/ns1.glb', 'models/ns2.glb'}
if not isinstance(manifest, dict) or not required.issubset(manifest):
    raise SystemExit('Web manifest is missing required resources')
actual = {path.relative_to(web).as_posix() for path in web.rglob('*') if path.is_file()}
if actual - {'manifest.json'} != manifest.keys():
    raise SystemExit('Web resources do not match the manifest')
for name, digest in manifest.items():
    with (web / name).open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != digest:
            raise SystemExit(f'Web SHA-256 mismatch: {name}')

locales = json.loads((web / 'locales.json').read_text(encoding='utf-8'))
if not all(locales.get(locale) for locale in ('en', 'ja', 'ko', 'zh-Hans', 'zh-Hant')):
    raise SystemExit('Web package is missing one or more locales')
print(f'Web manifest verified ({len(manifest)} files)')
PY

binary="$app/NSVault"
[[ -x "$binary" ]] || { echo 'Missing executable permission on NSVault' >&2; exit 1; }
[[ "$(xcrun lipo -archs "$binary")" == arm64 ]] || { echo 'Expected only arm64' >&2; exit 1; }
build=$(xcrun vtool -show-build "$binary")
printf '%s\n' "$build"
grep -Eq '^[[:space:]]*platform[[:space:]]+IOS[[:space:]]*$' <<< "$build"
grep -Eq '^[[:space:]]*minos[[:space:]]+17\.0([.]0)?[[:space:]]*$' <<< "$build"

if signature=$(codesign -dvv "$binary" 2>&1); then
  grep -qx 'Signature=adhoc' <<< "$signature" || { echo 'Expected only a linker ad hoc signature' >&2; exit 1; }
  codesign -d --entitlements :- "$binary" > "$staging/entitlements.plist"
  [[ ! -s "$staging/entitlements.plist" ]] || { echo 'Linker signature contains entitlements' >&2; exit 1; }
  echo 'Signing state: linker ad hoc only'
elif grep -q 'code object is not signed at all' <<< "$signature"; then
  echo 'Signing state: unsigned Mach-O'
else
  printf '%s\n' "$signature" >&2
  exit 1
fi
