#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
xcrun swiftc -module-cache-path "$build/cache" -swift-version 5 windows/tools/ExportModels.swift macOS/CartridgeModel.swift -o "$build/export"
"$build/export" "$build"
for generation in 1 2; do
  assimp export "$build/ns$generation.dae" "$build/ns$generation.glb" -fglb2 -embtex
  windows/node_modules/.bin/gltfpack -i "$build/ns$generation.glb" -o "windows/public/models/ns$generation.glb" -kn -cc -noq -si 0.55
done
