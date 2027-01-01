#!/bin/sh
# Create a clean Python 3.12 virtualenv from the hashed fixture lockfile.
# Usage: scripts/setup_fixture_env.sh [--lock PATH] [--python BIN] VENV_DIR
set -eu
unset CDPATH

usage() {
  echo "usage: scripts/setup_fixture_env.sh [--lock PATH] [--python BIN] VENV_DIR" >&2
  exit 1
}

W=$(cd "$(dirname "$0")/.." && pwd -P)
LOCK_FILE="$W/test/reference/requirements.lock"
PY_BIN=${PYTHON_BIN:-python3.12}
VENV_DIR=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --lock)
      [ "$#" -ge 2 ] || usage
      LOCK_FILE=$2
      shift 2
      ;;
    --python)
      [ "$#" -ge 2 ] || usage
      PY_BIN=$2
      shift 2
      ;;
    -h|--help)
      usage
      ;;
    -*)
      echo "unknown option: $1" >&2
      usage
      ;;
    *)
      [ -z "$VENV_DIR" ] || usage
      VENV_DIR=$1
      shift
      ;;
  esac
done

[ -n "$VENV_DIR" ] || usage
while [ "$VENV_DIR" != "/" ]; do
  case "$VENV_DIR" in
    */) VENV_DIR=${VENV_DIR%/} ;;
    *) break ;;
  esac
done

if [ ! -f "$LOCK_FILE" ]; then
  echo "missing lockfile: $LOCK_FILE" >&2
  exit 1
fi
if ! command -v "$PY_BIN" >/dev/null 2>&1; then
  echo "missing Python 3.12 executable: $PY_BIN" >&2
  exit 1
fi

"$PY_BIN" -c 'import sys
if sys.version_info[:2] != (3, 12):
    raise SystemExit(f"expected Python 3.12, got {sys.version}")'

PARENT_DIR=$(dirname -- "$VENV_DIR")
if [ ! -d "$PARENT_DIR" ]; then
  mkdir -p -- "$PARENT_DIR"
fi

CREATED_VENV=0
cleanup() {
  if [ "$CREATED_VENV" -eq 1 ]; then
    rm -rf -- "$VENV_DIR"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if ! mkdir -- "$VENV_DIR" 2>/dev/null; then
  echo "destination already exists or cannot be created cleanly: $VENV_DIR" >&2
  exit 1
fi
CREATED_VENV=1

"$PY_BIN" -m venv "$VENV_DIR"
"$VENV_DIR/bin/python" -m pip install --require-hashes --no-input -r "$LOCK_FILE"
"$VENV_DIR/bin/python" -c 'import statsmodels
if statsmodels.__version__ != "0.14.6":
    raise SystemExit(f"expected statsmodels 0.14.6, got {statsmodels.__version__}")'
CREATED_VENV=0
