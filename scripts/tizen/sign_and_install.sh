#!/usr/bin/env bash
# Sign (optional) and sideload a Plezy .tpk package onto a Samsung Tizen TV.
set -euo pipefail

DO_SIGN=1
USE_TIZEN_INSTALL=0
POSITIONAL=()

usage() {
  cat <<'EOF'
Usage: scripts/tizen/sign_and_install.sh [options] <path-to.tpk> <tv-ip> [security-profile]

Arguments:
  <path-to.tpk>       Path to the built .tpk file (e.g. build/tizen/tpk/com.edde746.plezy-2.26.0.tpk)
  <tv-ip>             TV IP address (port 26101 is appended if omitted)
  [security-profile]  Samsung Tizen security profile name (required unless --no-sign is passed)

Options:
  --no-sign             Skip re-signing (use when the .tpk is already signed with your TV DUID cert)
  --use-tizen-install   Install via `tizen install` instead of `sdb install`
  -h, --help            Show this help text

Notes:
  - Signing is performed on a copy inside a writable temporary directory so your
    original .tpk is left untouched and `tizen` never fails on read-only paths.
  - On upgrade failures with "Author certificate not match", uninstall the
    existing Plezy app from the TV first, then re-run this script.
  - Retail Tizen 9.0/10.0 TVs enforce `intershell_support:disabled` and
    `secure_protocol:enabled`, so `sdb shell` and `sdb dlog` return empty/denied.
    For Dart console logs, run `flutter-tizen -d <tv-ip>:26101 run` in the foreground.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-sign)
      DO_SIGN=0
      shift
      ;;
    --use-tizen-install)
      USE_TIZEN_INSTALL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      POSITIONAL+=("$@")
      break
      ;;
    -*)
      echo "ERROR: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done

if [[ ${#POSITIONAL[@]} -lt 2 || ${#POSITIONAL[@]} -gt 3 ]]; then
  usage >&2
  exit 1
fi

INPUT_TPK="${POSITIONAL[0]}"
TV_INPUT="${POSITIONAL[1]}"
SECURITY_PROFILE="${POSITIONAL[2]:-}"

if [[ ! -f "$INPUT_TPK" ]]; then
  echo "ERROR: TPK file not found: $INPUT_TPK" >&2
  exit 1
fi

if [[ "$DO_SIGN" -eq 1 && -z "$SECURITY_PROFILE" ]]; then
  cat >&2 <<'EOF'
ERROR: A security profile name is required when signing.
List configured profiles with: tizen security-profiles list
Or pass --no-sign if the .tpk is already signed with your TV DUID certificate.
EOF
  exit 1
fi

if ! command -v sdb >/dev/null 2>&1; then
  cat >&2 <<'EOF'
ERROR: 'sdb' was not found in PATH.
Add your Tizen SDK tools directory to PATH (e.g. ~/tizen-studio/tools or
~/.tizen-extension-platform/server/sdktools/data/tools).
EOF
  exit 1
fi

if [[ "$DO_SIGN" -eq 1 || "$USE_TIZEN_INSTALL" -eq 1 ]]; then
  if ! command -v tizen >/dev/null 2>&1; then
    cat >&2 <<'EOF'
ERROR: 'tizen' CLI was not found in PATH.
Add your Tizen SDK ide/bin directory to PATH (e.g. ~/tizen-studio/tools/ide/bin).
EOF
    exit 1
  fi
fi

if [[ "$TV_INPUT" == *:* ]]; then
  TV_SERIAL="$TV_INPUT"
else
  TV_SERIAL="${TV_INPUT}:26101"
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

TPK_BASENAME="$(basename "$INPUT_TPK")"
WORK_TPK="${TMP_DIR}/${TPK_BASENAME}"
cp "$INPUT_TPK" "$WORK_TPK"
chmod u+w "$WORK_TPK"

echo "==> Connecting to TV at ${TV_SERIAL}"
sdb connect "$TV_SERIAL"

DEVICES_OUTPUT="$(sdb devices)"
echo "$DEVICES_OUTPUT"
if ! awk -v target="$TV_SERIAL" '$1 == target && $2 == "device" { found = 1 } END { exit(found ? 0 : 1) }' <<<"$DEVICES_OUTPUT"; then
  cat >&2 <<EOF
ERROR: TV '${TV_SERIAL}' is not listed in 'device' state in sdb devices.
Verify that:
  1. Developer Mode is enabled on the TV (Apps -> App Settings -> 12345).
  2. This computer's current LAN IP is entered as the Host PC IP and the TV was restarted.
  3. No other sdb client (such as Certificate Manager) is holding the TV connection.
EOF
  exit 1
fi

if [[ "$DO_SIGN" -eq 1 ]]; then
  echo "==> Signing ${TPK_BASENAME} with security profile '${SECURITY_PROFILE}'"
  tizen package -t tpk -s "$SECURITY_PROFILE" -- "$WORK_TPK"
  SIGNED_TPK="$(python3 -c 'import pathlib, sys; p = sorted(pathlib.Path(sys.argv[1]).glob("*.tpk"), key=lambda x: x.stat().st_mtime, reverse=True); print(p[0] if p else "")' "$TMP_DIR")"
  if [[ -z "$SIGNED_TPK" || ! -f "$SIGNED_TPK" ]]; then
    echo "ERROR: Signing completed but no .tpk was found in temporary directory." >&2
    exit 1
  fi
  INSTALL_TPK="$SIGNED_TPK"
else
  INSTALL_TPK="$WORK_TPK"
fi

INSTALL_LOG="${TMP_DIR}/install.log"
set +e
if [[ "$USE_TIZEN_INSTALL" -eq 1 ]]; then
  echo "==> Installing $(basename "$INSTALL_TPK") via tizen install to ${TV_SERIAL}"
  (cd "$TMP_DIR" && tizen install -n "$(basename "$INSTALL_TPK")" -s "$TV_SERIAL" -- "$TMP_DIR") 2>&1 | tee "$INSTALL_LOG"
  INSTALL_RC=${PIPESTATUS[0]}
else
  echo "==> Installing $(basename "$INSTALL_TPK") via sdb install to ${TV_SERIAL}"
  sdb -s "$TV_SERIAL" install "$INSTALL_TPK" 2>&1 | tee "$INSTALL_LOG"
  INSTALL_RC=${PIPESTATUS[0]}
fi
set -e

if [[ "$INSTALL_RC" -ne 0 ]] || grep -qiE 'val\[fail\]|error:|failed|Author certificate not match|signature is invalid|not authorized' "$INSTALL_LOG"; then
  echo "" >&2
  echo "ERROR: Installation failed (exit code ${INSTALL_RC})." >&2
  if grep -qi 'Author certificate not match' "$INSTALL_LOG"; then
    cat >&2 <<'EOF'
Hint: The TV already has Plezy installed with a different Author certificate.
Uninstall the existing app on the TV first, then re-run this script.
EOF
  elif grep -qiE 'signature is invalid|not authorized' "$INSTALL_LOG"; then
    cat >&2 <<'EOF'
Hint: Verify your Samsung Distributor certificate includes this TV's DUID
and that the TV date/time is correct.
EOF
  fi
  exit 1
fi

cat <<EOF

==> Install succeeded on ${TV_SERIAL}.
Note: Retail Tizen 9.0/10.0 TVs restrict shell access (intershell_support:disabled),
so 'sdb shell' and 'sdb dlog' are blocked. For live Dart logs during development, use:
  flutter-tizen -d ${TV_SERIAL} run
EOF
