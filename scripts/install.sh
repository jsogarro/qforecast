#!/bin/sh
# Install qforecast and its pinned dependencies into a QPATH module directory.
# Usage: scripts/install.sh [--dir DIR] [--deps-only] [--version VER] [--qstats-source URL_OR_PATH]
set -eu
unset CDPATH

usage() {
  echo "usage: scripts/install.sh [--dir DIR] [--deps-only] [--version VER] [--qstats-source URL_OR_PATH]" >&2
  exit 1
}

W=$(cd "$(dirname "$0")/.." && pwd -P)
PKG_FILE=${QPKG_JSON:-"$W/qpkg.json"}
DIR=""
DEPS_ONLY=0
VERSION_ARG=""
QSTATS_SRC=${QSTATS_SOURCE:-}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dir)
      [ "$#" -ge 2 ] || usage
      DIR=$2
      shift 2
      ;;
    --deps-only)
      DEPS_ONLY=1
      shift
      ;;
    --version)
      [ "$#" -ge 2 ] || usage
      VERSION_ARG=$2
      shift 2
      ;;
    --qstats-source)
      [ "$#" -ge 2 ] || usage
      QSTATS_SRC=$2
      shift 2
      ;;
    -h|--help)
      usage
      ;;
    *)
      echo "unknown option: $1" >&2
      usage
      ;;
  esac
done

if [ -z "$DIR" ]; then
  if [ -n "${QPATH:-}" ]; then
    DIR=${QPATH%%:*}
  else
    DIR="$HOME/q/mod"
  fi
fi

if [ ! -f "$PKG_FILE" ]; then
  echo "missing manifest: $PKG_FILE" >&2
  exit 1
fi

# Extract a string field from the "qstats" object inside top-level "dependencies" in qpkg.json.
qstats_field() {
  awk -v k="$1" '
    {
      n = length($0); i = 1
      while (i <= n) {
        c = substr($0, i, 1)
        if (c == "\"") {
          j = i + 1
          while (j <= n) {
            ch = substr($0, j, 1)
            if (ch == "\\") { j += 2; continue }
            if (ch == "\"") break
            j++
          }
          tok = substr($0, i + 1, j - i - 1)
          i = j + 1
          if (want_val) { print tok; exit 0 }
          if (depth == 1 && tok == "dependencies") { pend_deps = 1 }
          else if (in_deps && depth == 2 && tok == "qstats") { pend_qs = 1 }
          else if (in_qs && depth == 3 && tok == k) { pend_k = 1 }
          continue
        }
        if (c == " " || c == "\t" || c == "\r") { i++; continue }
        if (pend_deps == 1) { pend_deps = (c == ":") ? 2 : 0 }
        else if (pend_deps == 2) { pend_deps = 0; if (c == "{") { depth++; in_deps = 1; i++; continue } }
        if (pend_qs == 1) { pend_qs = (c == ":") ? 2 : 0 }
        else if (pend_qs == 2) { pend_qs = 0; if (c == "{") { depth++; in_qs = 1; i++; continue } }
        if (pend_k == 1) { if (c == ":") { want_val = 1 }; pend_k = 0; i++; continue }
        if (want_val) { want_val = 0 }
        if (c == "{") depth++
        else if (c == "}") {
          if (in_qs && depth == 3) in_qs = 0
          if (in_deps && depth == 2) in_deps = 0
          depth--
        }
        i++
      }
    }
  ' "$PKG_FILE"
}

top_version() {
  awk '
    {
      n = length($0); i = 1
      while (i <= n) {
        c = substr($0, i, 1)
        if (c == "\"") {
          j = i + 1
          while (j <= n) {
            ch = substr($0, j, 1)
            if (ch == "\\") { j += 2; continue }
            if (ch == "\"") break
            j++
          }
          tok = substr($0, i + 1, j - i - 1)
          i = j + 1
          if (want_val) { print tok; exit 0 }
          if (depth == 1 && tok == "version") { expect_colon = 1 }
          continue
        }
        if (c == " " || c == "\t" || c == "\r") { i++; continue }
        if (expect_colon) {
          if (c == ":") { want_val = 1 }
          expect_colon = 0
          i++; continue
        }
        if (want_val) { want_val = 0 }
        if (c == "{") depth++
        else if (c == "}") depth--
        i++
      }
    }
  ' "$PKG_FILE"
}

is_hex() {
  val=$1
  len=$2
  [ "${#val}" -eq "$len" ] || return 1
  case "$val" in
    *[!0-9a-fA-F]*) return 1 ;;
    *) return 0 ;;
  esac
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    echo "missing sha256sum and shasum" >&2
    exit 1
  fi
}

T=$(mktemp -d)
cleanup() { rm -rf "$T"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
trap 'exit 141' PIPE

mkdir -p "$DIR"
DIR=$(cd "$DIR" && pwd -P)

# Install pinned qstats dependency
qs_archive=$(qstats_field archive_url)
qs_tag=$(qstats_field tag)
qs_sha=$(qstats_field sha256)
qs_git=$(qstats_field git)
qs_ref=$(qstats_field commit)
[ -n "$qs_ref" ] || qs_ref=$(qstats_field ref)

if [ -n "$qs_archive" ] || [ -n "$qs_tag" ]; then
  url=$qs_archive
  if [ -z "$url" ]; then
    [ -n "$qs_git" ] || { echo "qpkg.json qstats missing git or archive_url" >&2; exit 1; }
    url="${qs_git%/}/archive/refs/tags/${qs_tag}.tar.gz"
  fi
  [ -n "$qs_sha" ] || { echo "qpkg.json qstats archive install requires sha256" >&2; exit 1; }
  is_hex "$qs_sha" 64 || { echo "invalid qstats sha256: $qs_sha" >&2; exit 1; }
  case "$url" in
    file://*) cp -- "${url#file://}" "$T/qstats.tar.gz" ;;
    *) curl --proto '=https' --tlsv1.2 -fsSL "$url" -o "$T/qstats.tar.gz" ;;
  esac
  got=$(sha256_file "$T/qstats.tar.gz")
  if [ "$got" != "$qs_sha" ]; then
    echo "qstats sha256 checksum mismatch: expected $qs_sha got $got" >&2
    exit 1
  fi
  mkdir -p "$T/extract"
  tar -xzf "$T/qstats.tar.gz" -C "$T/extract"
  top=""
  for d in "$T/extract"/*; do
    if [ -d "$d" ]; then
      top=$d
      break
    fi
  done
  [ -n "$top" ] || { echo "qstats archive did not unpack a directory" >&2; exit 1; }
  rm -rf "$DIR/qstats"
  mv "$top" "$DIR/qstats"
elif [ -n "$qs_ref" ]; then
  is_hex "$qs_ref" 40 || { echo "invalid qstats commit/ref: $qs_ref" >&2; exit 1; }
  src=${QSTATS_SRC:-$qs_git}
  [ -n "$src" ] || { echo "qpkg.json qstats missing git URL" >&2; exit 1; }
  git clone --quiet -- "$src" "$T/qstats_repo"
  git -C "$T/qstats_repo" checkout --quiet --detach "$qs_ref" --
  got_ref=$(git -C "$T/qstats_repo" rev-parse HEAD)
  if [ "$got_ref" != "$qs_ref" ]; then
    echo "qstats git ref mismatch: expected $qs_ref got $got_ref" >&2
    exit 1
  fi
  rm -rf "$T/qstats_repo/.git"
  rm -rf "$DIR/qstats"
  mv "$T/qstats_repo" "$DIR/qstats"
else
  echo "qpkg.json qstats entry must define tag/archive_url or commit/ref" >&2
  exit 1
fi

if [ "$DEPS_ONLY" -eq 0 ]; then
  if [ -n "$VERSION_ARG" ]; then
    pkg_ver=$(top_version)
    if [ "$VERSION_ARG" != "$pkg_ver" ]; then
      echo "requested version $VERSION_ARG does not match local qpkg.json version $pkg_ver" >&2
      exit 1
    fi
  fi
  mkdir -p "$T/qforecast"
  for item in init.q qpkg.json VERSION LICENSE CHANGELOG.md q sf hts mlf prophet pmd docs examples; do
    [ -e "$W/$item" ] && cp -R "$W/$item" "$T/qforecast/"
  done
  rm -rf "$DIR/qforecast"
  mv "$T/qforecast" "$DIR/qforecast"
fi

q_dir=$(printf '%s' "$DIR" | sed "s/'/'\\\\''/g")
printf "export QPATH='%s'\n" "$q_dir"
