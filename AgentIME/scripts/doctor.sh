#!/usr/bin/env bash
# Diagnose why Code IME might not show in System Settings
set -euo pipefail
DEST="$HOME/Library/Input Methods/Code.app"

echo "==> path"
ls -la "$DEST" 2>/dev/null || { echo "MISSING: $DEST"; exit 1; }

echo "==> Info.plist keys"
plutil -extract ComponentInputModeDict raw -o - "$DEST/Contents/Info.plist" >/dev/null && echo "ComponentInputModeDict: OK" || echo "ComponentInputModeDict: MISSING"
plutil -extract CFBundleIdentifier raw -o - "$DEST/Contents/Info.plist"
plutil -extract InputMethodServerControllerClass raw -o - "$DEST/Contents/Info.plist"

echo "==> bundle id contains inputmethod?"
BID=$(plutil -extract CFBundleIdentifier raw -o - "$DEST/Contents/Info.plist")
[[ "$BID" == *inputmethod* ]] && echo "OK: $BID" || echo "BAD: bundle id must contain inputmethod"

echo "==> codesign"
codesign -dv "$DEST" 2>&1 | head -8 || true

echo "==> try launch once (should stay as UIElement)"
open "$DEST" || true
sleep 1
pgrep -lf "/Input Methods/Code" || echo "(no running process yet — normal until selected as input source)"

echo "==> registered input sources mentioning Code/agentime"
# list via python Carbon if available
python3 - <<'PY' 2>/dev/null || true
import ctypes, ctypes.util
# Fallback: use `defaults` / mdls
print("(use System Settings after logout)")
PY

echo ""
echo "提示: 自定义 IMK 第一次几乎都要「注销重登」才会出现在添加列表。"
echo "添加时请在左侧点「简体中文」，不要只在「其他」里搜 code。"
