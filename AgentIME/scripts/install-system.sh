#!/usr/bin/env bash
# Install Code IME system-wide.
# 铁律：先删旧（用户+系统+LS 注册），再装唯一一份新的。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SRC="$ROOT/dist/Code.app"
DEST="/Library/Input Methods/Code.app"
ENT="$ROOT/AgentIME/Resources/Code.entitlements"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

[[ -d "$SRC" ]] || { echo "missing $SRC — run AgentIME/scripts/build.sh first"; exit 1; }

echo "==> smoke test before install"
bash "$ROOT/AgentIME/scripts/smoke-pinyin.sh"

echo "==> 先删旧再装新"
bash "$ROOT/AgentIME/scripts/uninstall-ime.sh"

echo "==> install single copy → $DEST (需要本机密码)"
sudo mkdir -p "/Library/Input Methods"
sudo rm -rf "$DEST"
sudo cp -R "$SRC" "$DEST"
sudo xattr -cr "$DEST" || true
sudo codesign --force --deep --sign - --entitlements "$ENT" "$DEST"
"$LSREG" -f "$DEST" || true

# 禁止再留用户目录副本
rm -rf "$HOME/Library/Input Methods/Code.app" 2>/dev/null || true
# dist 只作构建产物，不要再 lsregister
"$LSREG" -u "$SRC" 2>/dev/null || true

# 只 enable 一次；不要反复跑以免设置里堆条目
"$ROOT/dist/bin/enable-code-ime" "$DEST" || true

echo ""
echo "已替换为唯一一份 Code。若列表仍异常：注销重登后再看。"
echo "系统设置 → 键盘 → 输入法 → 应只有一个 Code。"
