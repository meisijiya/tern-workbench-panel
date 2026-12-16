#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"
bash test/build.sh "${LUAU:-luau}"
bash test/smoke.sh
