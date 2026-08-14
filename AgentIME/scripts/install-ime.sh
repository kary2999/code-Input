#!/usr/bin/env bash
# Install Code under 简体中文 (zh-Hans).
# 铁律：先删旧再装新；系统目录与用户目录绝不同时存在两份 Code.app。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
APP_SRC="$REPO/dist/Code.app"
USER_DEST="$HOME/Library/Input Methods/Code.app"
SYS_DEST="/Library/Input Methods/Code.app"
ENT="$ROOT/Resources/Code.entitlements"
SDK="$(xcrun --show-sdk-path)"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

"$ROOT/scripts/build.sh"

echo "==> build enable helper"
swiftc -O -parse-as-library -target "arm64-apple-macosx13.0" -sdk "$SDK" \
  -framework Carbon \
  -o "$REPO/dist/bin/enable-code-ime" \
  "$ROOT/Sources/tools/EnableCodeIME.swift"

echo "==> 先删旧再装新"
bash "$ROOT/scripts/uninstall-ime.sh"

install_to() {
  local dest="$1"
  local dir
  dir="$(dirname "$dest")"
  echo "==> install → $dest"
  mkdir -p "$dir"
  rm -rf "$dest"
  cp -R "$APP_SRC" "$dest"
  xattr -cr "$dest" 2>/dev/null || true
  codesign --force --deep --sign - --entitlements "$ENT" "$dest"
  "$LSREG" -f "$dest" || true
  # dist 不注册，避免第三份
  "$LSREG" -u "$APP_SRC" 2>/dev/null || true
}

# Prefer system-wide (more reliable discovery in 简体中文)
if [[ "$(id -u)" -eq 0 ]]; then
  install_to "$SYS_DEST"
  rm -rf "$USER_DEST" 2>/dev/null || true
elif sudo -n true 2>/dev/null; then
  sudo bash -c "mkdir -p '/Library/Input Methods' && rm -rf '$SYS_DEST' && cp -R '$APP_SRC' '$SYS_DEST' && codesign --force --deep --sign - --entitlements '$ENT' '$SYS_DEST'"
  "$LSREG" -f "$SYS_DEST" || true
  "$LSREG" -u "$APP_SRC" 2>/dev/null || true
  rm -rf "$USER_DEST" 2>/dev/null || true
  echo "已用 sudo 装到 /Library/Input Methods/Code.app（唯一一份）"
else
  echo "未检测到免密 sudo，改装到用户目录（发现率略低）"
  echo "推荐你手动执行："
  echo "  sudo bash $ROOT/scripts/install-system.sh"
  # 用户目录安装前确保系统目录也空（若无权限则提示）
  if [[ -d "$SYS_DEST" ]]; then
    echo "警告：系统目录仍有 Code.app，请先 sudo rm -rf \"$SYS_DEST\"，否则会重复"
  fi
  install_to "$USER_DEST"
fi

echo "==> try enable once (zh-Hans)"
"$REPO/dist/bin/enable-code-ime" "${SYS_DEST:-$USER_DEST}" 2>/dev/null \
  || "$REPO/dist/bin/enable-code-ime" || true

echo ""
echo "语言归属: zh-Hans → 左侧点「简体中文」添加；列表里只能有一个 Code。"
echo "若菜单栏没有：系统设置 → 键盘 → 输入法 → + → 简体中文 → Code（只加一次）"
