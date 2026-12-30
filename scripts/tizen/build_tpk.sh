#!/usr/bin/env bash
# Build a Plezy Tizen 10.0 TV .tpk package using flutter-tizen.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD_MODE="--release"
SECURITY_PROFILE=""
TRANSCODE_PROTOCOL=""
RUN_PUB_GET=1
EXTRA_ARGS=()

usage() {
  cat <<'EOF'
Usage: scripts/tizen/build_tpk.sh [options] [-- <extra flutter-tizen args>]

Options:
  --release                      Build in release mode (default)
  --profile                      Build in profile mode
  --debug                        Build in debug mode
  -s, --security-profile <name>  Sign with the named Tizen security profile
  --transcode-protocol <p>       Set default Tizen transcode protocol: dash or hls
  --no-pub                       Skip `flutter-tizen pub get`
  -h, --help                     Show this help text

Environment variables passed automatically to Dart:
  TIZEN_BUILD=true
  ENABLE_SENTRY=false
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --release|--profile|--debug)
      BUILD_MODE="$1"
      shift
      ;;
    -s|--security-profile)
      if [[ $# -lt 2 || -z "$2" || "$2" == -* ]]; then
        echo "ERROR: $1 requires a security profile name." >&2
        exit 1
      fi
      SECURITY_PROFILE="$2"
      shift 2
      ;;
    --transcode-protocol)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "ERROR: $1 requires a value ('dash' or 'hls')." >&2
        exit 1
      fi
      case "$2" in
        dash|hls)
          TRANSCODE_PROTOCOL="$2"
          ;;
        *)
          echo "ERROR: --transcode-protocol must be 'dash' or 'hls' (got '$2')." >&2
          exit 1
          ;;
      esac
      shift 2
      ;;
    --no-pub)
      RUN_PUB_GET=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      EXTRA_ARGS+=("$@")
      break
      ;;
    *)
      EXTRA_ARGS+=("$1")
      shift
      ;;
  esac
done

if ! command -v flutter-tizen >/dev/null 2>&1; then
  cat >&2 <<'EOF'
ERROR: 'flutter-tizen' was not found in PATH.
Install flutter-tizen (tag 3.50.1-tizen.1.0.2 or compatible) and add its bin/
directory to PATH. See TIZEN.md for setup instructions.
EOF
  exit 1
fi

cd "$ROOT_DIR"

if [[ "$RUN_PUB_GET" -eq 1 ]]; then
  echo "==> Running flutter-tizen pub get"
  flutter-tizen pub get
fi

PUBSPEC_PATH="$ROOT_DIR/pubspec.yaml"
PUBSPEC_BACKUP=""
cleanup_pubspec() {
  if [[ -n "$PUBSPEC_BACKUP" && -f "$PUBSPEC_BACKUP" ]]; then
    cat "$PUBSPEC_BACKUP" > "$PUBSPEC_PATH"
    rm -f "$PUBSPEC_BACKUP"
  fi
}

PUBSPEC_BACKUP="$(mktemp)"
cp "$PUBSPEC_PATH" "$PUBSPEC_BACKUP"
trap cleanup_pubspec EXIT

echo "==> Temporarily configuring sqlite3 build hook to use system /usr/lib/libsqlite3.so.0"
python3 - "$PUBSPEC_PATH" <<'PY'
import pathlib
import re
import sys

pubspec_path = pathlib.Path(sys.argv[1])
content = pubspec_path.read_text(encoding="utf-8")

if re.search(r"^hooks\s*:", content, flags=re.MULTILINE):
    print(
        "ERROR: pubspec.yaml already defines a top-level 'hooks:' section; "
        "refusing to append a duplicate key for the Tizen sqlite3 override.",
        file=sys.stderr,
    )
    sys.exit(1)

if content and not content.endswith("\n"):
    content += "\n"

content += (
    "\n"
    "hooks:\n"
    "  user_defines:\n"
    "    sqlite3:\n"
    "      source: system\n"
    "      name_linux: /usr/lib/libsqlite3.so.0\n"
)
pubspec_path.write_text(content, encoding="utf-8")
PY

if [[ -d "$ROOT_DIR/.dart_tool/flutter_build" ]]; then
  echo "==> Clearing stale native asset hook caches"
  find "$ROOT_DIR/.dart_tool/flutter_build" -maxdepth 2 \
    \( -name 'build_hooks_result.json' -o -name 'link_hooks_result.json' -o -name 'native_assets.json' -o -name 'native_assets' \) \
    -exec rm -rf {} +
fi

BUILD_ARGS=(
  build tpk
  --no-pub
  --device-profile tv
  --target-arch arm
  "$BUILD_MODE"
  --dart-define=TIZEN_BUILD=true
  --dart-define=ENABLE_SENTRY=false
)

if [[ -n "$SECURITY_PROFILE" ]]; then
  BUILD_ARGS+=(--security-profile "$SECURITY_PROFILE")
fi

if [[ -n "$TRANSCODE_PROTOCOL" ]]; then
  BUILD_ARGS+=(--dart-define="TIZEN_TRANSCODE_PROTOCOL=${TRANSCODE_PROTOCOL}")
fi

if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
  BUILD_ARGS+=("${EXTRA_ARGS[@]}")
fi

echo "==> Running: flutter-tizen ${BUILD_ARGS[*]}"
flutter-tizen "${BUILD_ARGS[@]}"

TPK_DIR="$ROOT_DIR/build/tizen/tpk"
if [[ ! -d "$TPK_DIR" ]]; then
  echo "ERROR: Expected TPK output directory not found: $TPK_DIR" >&2
  exit 1
fi

TPK_PATH="$(python3 -c 'import pathlib, sys; p = sorted(pathlib.Path(sys.argv[1]).glob("*.tpk"), key=lambda x: x.stat().st_mtime, reverse=True); print(p[0] if p else "")' "$TPK_DIR")"
if [[ -z "$TPK_PATH" || ! -f "$TPK_PATH" ]]; then
  echo "ERROR: No .tpk artifact found under $TPK_DIR" >&2
  exit 1
fi

python3 - "$TPK_PATH" <<'PY'
import json
import sys
import zipfile

tpk_path = sys.argv[1]
manifest_entry = "res/flutter_assets/NativeAssetsManifest.json"
asset_key = "package:sqlite3/src/ffi/libsqlite3.g.dart"
expected = ["system", "/usr/lib/libsqlite3.so.0"]

with zipfile.ZipFile(tpk_path) as zf:
    names = zf.namelist()
    if "lib/libsqlite3.so" in names:
        print(
            f"ERROR: {tpk_path} unexpectedly bundles lib/libsqlite3.so "
            "(expected system /usr/lib/libsqlite3.so.0).",
            file=sys.stderr,
        )
        sys.exit(1)

    if manifest_entry not in names:
        print(
            f"ERROR: {tpk_path} is missing {manifest_entry}.",
            file=sys.stderr,
        )
        sys.exit(1)

    manifest = json.loads(zf.read(manifest_entry).decode("utf-8"))

actual = (
    manifest.get("native-assets", {})
    .get("linux_arm", {})
    .get(asset_key)
)
if actual != expected:
    print(
        f"ERROR: Unexpected native asset mapping for {asset_key} in {manifest_entry}: "
        f"got {actual!r}, expected {expected!r}.",
        file=sys.stderr,
    )
    sys.exit(1)

print(
    f"==> Verified {tpk_path}: omits lib/libsqlite3.so and maps {asset_key} -> {expected}"
)
PY

TPK_SIZE="$(du -h "$TPK_PATH" | cut -f1)"
echo "==> Built TPK: $TPK_PATH ($TPK_SIZE)"
