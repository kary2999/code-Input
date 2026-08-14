#!/usr/bin/env bash
# 上屏前自测：词库加载 + 常用拼音必须出简体汉字。失败则禁止安装。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CLI="$ROOT/dist/bin/agentime"
[[ -x "$CLI" ]] || { echo "missing CLI — run build.sh first"; exit 1; }

fail=0
check() {
  local q="$1" expect="$2"
  local out
  out="$("$CLI" pinyin "$q" 2>/dev/null | sed -n '1,6p')"
  if ! printf '%s\n' "$out" | grep -q -- "$expect"; then
    echo "FAIL: pinyin '$q' expected to contain '$expect'"
    echo "$out"
    fail=1
  else
    echo "OK: $q → has $expect"
  fi
}

echo "==> smoke lexicon via CLI"
check nihao 你好
check shenme 什么
check women 我们
check yige 一个
check zhege 这个
check wo 我
check de 的
check zhongguo 中国
check zenmeban 怎么办
check ni 你

# Must not be FALLBACK seed only
if "$CLI" pinyin nihao 2>&1 | grep -q "FALLBACK seed"; then
  echo "FAIL: using FALLBACK seed — words.lex not loaded"
  fail=1
fi
if ! "$CLI" pinyin nihao 2>&1 | grep -q "lexicon: .*from"; then
  # log goes to stderr via NSLog — already mixed
  true
fi

# Installed app must have words.lex if present
if [[ -d "/Library/Input Methods/Code.app" ]]; then
  [[ -f "/Library/Input Methods/Code.app/Contents/Resources/pinyin/words.lex" ]] \
    || { echo "FAIL: installed app missing words.lex"; fail=1; }
  ver="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "/Library/Input Methods/Code.app/Contents/Info.plist")"
  echo "installed version: $ver"
fi

if [[ "$fail" -ne 0 ]]; then
  echo "SMOKE FAILED"
  exit 1
fi
echo "SMOKE PASSED"
