#!/usr/bin/env bash
# Compatibility wrapper. The cross-platform runner is scripts/test.py.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 -I "$ROOT/scripts/test.py" "$@"
