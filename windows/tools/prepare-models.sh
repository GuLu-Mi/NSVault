#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
xcrun swiftc -module-cache-path "$build/cache" -swift-version 5 windows/tools/ExportModels.swift macOS/CartridgeModel.swift -o "$build/export"
if [[ $# -eq 0 ]]; then set -- ns1 ns2 ns1-green; fi
"$build/export" "$build" "$@"
for model in "$@"; do
  assimp export "$build/$model.dae" "$build/$model.glb" -fglb2 -embtex
  windows/node_modules/.bin/gltfpack -i "$build/$model.glb" -o "windows/public/models/$model.glb" -kn -cc -noq -si 0.55
done
