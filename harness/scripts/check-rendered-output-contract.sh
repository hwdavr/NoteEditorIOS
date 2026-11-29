#!/usr/bin/env bash
# iOS rendered-output evidence contract (Swift source checks); see swift_contract_checker.py.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$SCRIPT_DIR/swift_contract_checker.py" rendered-output "$@"
