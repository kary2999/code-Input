#!/usr/bin/env bash
# Compatibility self-check for Code IME
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
APP="${1:-$HOME/Library/Input Methods/Code.app}"
DIST_APP="$REPO/dist/Code.app"

echo "=== Code IME compatibility doctor ==="
sw_vers
echo "arch: $(uname -m)"

MAJOR=$(sw_vers -productVersion | cut -d. -f1)
if [[ "$MAJOR" -lt 13 ]]; then
  echo "FAIL: need macOS 13+"
  exit 2
else
  echo "OS major $MAJOR: OK (>=13)"
fi
if [[ "$MAJOR" -gt 26 ]]; then
  echo "WARN: newer than tested window (13–26); smoke-test after upgrade"
fi

check_app() {
  local path="$1"
  echo "--- $path"
  [[ -d "$path" ]] || { echo "missing"; return 1; }
  plutil -extract LSMinimumSystemVersion raw -o - "$path/Contents/Info.plist" 2>/dev/null || echo "(no LSMinimumSystemVersion)"
  plutil -extract UIDesignRequiresCompatibility raw -o - "$path/Contents/Info.plist" 2>/dev/null || echo "(no UIDesignRequiresCompatibility)"
  plutil -extract ComponentInputModeDict raw -o - "$path/Contents/Info.plist" >/dev/null \
    && echo "ComponentInputModeDict: OK" || echo "ComponentInputModeDict: MISSING"
  BID=$(plutil -extract CFBundleIdentifier raw -o - "$path/Contents/Info.plist")
  CONN=$(plutil -extract InputMethodConnectionName raw -o - "$path/Contents/Info.plist")
  echo "bundle: $BID"
  echo "connection: $CONN"
  [[ "$CONN" == "${BID}_Connection" ]] && echo "NSConnection name: OK" || echo "NSConnection name: BAD (must be BundleID_Connection)"
  if codesign -d --entitlements - "$path" 2>&1 | grep -q "com.apple.security.app-sandbox"; then
    echo "sandbox entitlement: OK"
  else
    echo "sandbox entitlement: missing/unreadable"
  fi
  lipo -info "$path/Contents/MacOS/Code" 2>/dev/null || file "$path/Contents/MacOS/Code"
}

echo ""
if [[ -d "$DIST_APP" ]]; then check_app "$DIST_APP"; fi
echo ""
if [[ -d "$APP" ]]; then check_app "$APP"; else echo "Installed app not found: $APP"; fi

echo ""
echo "After OS upgrade checklist:"
echo "  1. ./scripts/build.sh && ./scripts/install-ime.sh"
echo "  2. Logout/login"
echo "  3. System Settings → Keyboard → Input Sources → 简体中文 → Code"
echo "  4. Smoke: nh / srf / ~prompt Enter"
