#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 || "${1##*/}" != NSVault.app || "$2" != *.ipa ]]; then
  echo "Usage: $0 path/to/NSVault.app path/to/output.ipa" >&2
  exit 2
fi

app="$(cd "$(dirname "$1")" && pwd -P)/NSVault.app"
if [[ ! -d "$app" || ! -f "$app/Info.plist" || -L "$app" ]]; then
  echo "Missing NSVault.app bundle: $app" >&2
  exit 1
fi

mkdir -p "$(dirname "$2")"
out_dir="$(cd "$(dirname "$2")" && pwd -P)"
ipa="$out_dir/${2##*/}"
if [[ -d "$ipa" ]]; then
  echo "IPA output path is a directory: $ipa" >&2
  exit 1
fi

staging=$(mktemp -d "$out_dir/.package-ipa.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
mkdir "$staging/Payload"
ditto --norsrc "$app" "$staging/Payload/NSVault.app"
ditto -c -k --norsrc --keepParent "$staging/Payload" "$staging/NSVault.ipa"
mv -f -- "$staging/NSVault.ipa" "$ipa"
printf '%s\n' "$ipa"
