#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"

# Use the same checksummed source archive and locked Node dependencies as the other builds.
bash macOS/prepare-covers.sh
npm ci --prefix windows
"${IOS_PYTHON:-python3}" ios/tools/prepare-web.py
