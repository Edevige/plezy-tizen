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

BUILD_ARGS=(
  build tpk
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

TPK_SIZE="$(du -h "$TPK_PATH" | cut -f1)"
echo "==> Built TPK: $TPK_PATH ($TPK_SIZE)"
