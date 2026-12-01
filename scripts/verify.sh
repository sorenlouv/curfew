#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test --disable-sandbox
bash scripts/package.sh
git diff --check
