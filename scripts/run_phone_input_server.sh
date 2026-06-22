#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON_BIN="${PYTHON_BIN:-python3}"
if [[ -x ".conda-env/bin/python" ]]; then
	PYTHON_BIN=".conda-env/bin/python"
elif [[ -x "/Users/family/Documents/gamea/.conda-env/bin/python" ]]; then
	PYTHON_BIN="/Users/family/Documents/gamea/.conda-env/bin/python"
fi

PHONE_INPUT_MODULE="${PHONE_INPUT_MODULE:-phone_input_server.main}"

if ! "$PYTHON_BIN" -c 'import importlib.util, sys
try:
    found = importlib.util.find_spec(sys.argv[1]) is not None
except ModuleNotFoundError:
    found = False
raise SystemExit(0 if found else 1)' "$PHONE_INPUT_MODULE"; then
	cat >&2 <<EOF
QR phone input server is not integrated in this branch.

Expected Python module: $PHONE_INPUT_MODULE
Override with PHONE_INPUT_MODULE=package.module when the implementation lands.

This helper intentionally does not start the legacy webcam/pose server.
See docs/12-qr-phone-controller-qa.md for the expected startup and QA flow.
EOF
	exit 64
fi

exec "$PYTHON_BIN" -m "$PHONE_INPUT_MODULE" "$@"
