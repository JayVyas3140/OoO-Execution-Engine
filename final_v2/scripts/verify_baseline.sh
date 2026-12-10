#!/usr/bin/env bash
# Verify that the optimization baseline (default: <repo>/optimization_baseline, override with OOO_BASELINE)
# matches the SHA-256 records made during the optimization work. Read-only. Exit 0 = all 16 files match.
# Usage: bash final_v2/scripts/verify_baseline.sh        (works from any directory)
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; P="$(dirname "$F")"
BL="${OOO_BASELINE:-$P/optimization_baseline}"
cd "$BL" || { echo "baseline directory not found: $BL" >&2; exit 2; }
sha256sum -c "$F/results/baseline_rtl_tb_raw.sha256"
