#!/usr/bin/env bash
# Runs the dummy robot; makes its own Python environment (.venv, numpy and Pillow) the first time.
#   tool/dummy_robot/run.sh --robot lite3
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if [ ! -x "$here/.venv/bin/python" ]; then
  echo "First run: setting up $here/.venv (numpy, Pillow)…"
  python3 -m venv "$here/.venv"
  "$here/.venv/bin/pip" install -q -r "$here/requirements.txt"
fi
exec "$here/.venv/bin/python" -u "$here/dummy_robot.py" "$@"  # -u: its log at once
