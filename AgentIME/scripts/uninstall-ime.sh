#!/usr/bin/env bash
# 先删旧再装新：卸掉所有 Code IME 副本，避免系统设置里堆出一串 Code。
set -euo pipefail
USER_DEST="${HOME}/Library/Input Methods/Code.app"
SYS_DEST="/Library/Input Methods/Code.app"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
DIST_APP="$REPO/dist/Code.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> stop Code IME"
killall Code 2>/dev/null || true

echo "==> remove installed copies (user + system)"
rm -rf "$USER_DEST" 2>/dev/null || true
if [[ -d "$SYS_DEST" ]]; then
  if [[ "$(id -u)" -eq 0 ]]; then
    rm -rf "$SYS_DEST"
  elif sudo -n true 2>/dev/null; then
    sudo rm -rf "$SYS_DEST"
  else
    # GUI 提权（Cursor/非 TTY 下 sudo 读不了密码）
    osascript -e "do shell script \"rm -rf '$SYS_DEST'\" with administrator privileges" 2>/dev/null \
      || echo "WARN: could not remove $SYS_DEST (need admin)"
  fi
fi

echo "==> unregister Launch Services（系统/用户/dist 全部注销，避免添加列表幽灵重复）"
"$LSREG" -u "$USER_DEST" 2>/dev/null || true
"$LSREG" -u "$SYS_DEST" 2>/dev/null || true
"$LSREG" -u "$DIST_APP" 2>/dev/null || true

echo "==> clear third-party input source prefs + IntlDataCache"
defaults delete com.apple.inputsources AppleEnabledThirdPartyInputSources 2>/dev/null || true
rm -f "${HOME}/Library/Preferences/com.apple.inputsources.plist" 2>/dev/null || true
CACHE="$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null || true)"
if [[ -n "${CACHE:-}" ]]; then
  rm -f "${CACHE}"/com.apple.IntlDataCache* 2>/dev/null || true
fi

echo "==> strip agentime from HIToolbox enabled list"
python3 - <<'PY' || true
import plistlib
from pathlib import Path
p = Path.home() / "Library/Preferences/com.apple.HIToolbox.plist"
if not p.exists():
    raise SystemExit(0)
data = plistlib.load(p.open("rb"))

def is_code(item):
    return "agentime" in str(item)

changed = False
for key in ["AppleEnabledInputSources", "AppleSelectedInputSources", "AppleInputSourceHistory"]:
    arr = data.get(key)
    if not isinstance(arr, list):
        continue
    new = [x for x in arr if not is_code(x)]
    if len(new) != len(arr):
        data[key] = new
        changed = True
        print(f"  {key}: {len(arr)} → {len(new)}")
if changed:
    plistlib.dump(data, p.open("wb"), fmt=plistlib.FMT_BINARY)
    print("  HIToolbox cleaned")
else:
    print("  HIToolbox already clean")
PY

echo "OK: Code IME uninstalled (ready for a single fresh install)"
