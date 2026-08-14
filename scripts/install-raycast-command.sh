#!/usr/bin/env bash
# 在本机人工执行：打开 Raycast 官方 prompts/import deeplink，导入「口语转Agent任务单」。
# 依据：ray.so 源码 makeQueryString → raycast://prompts/import?prompts=...
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JSON_FILE="$ROOT/raycast/口语转Agent任务单.import.json"
PROMPT_FILE="$ROOT/raycast/口语转Agent任务单.prompt.txt"

die() { echo "错误: $*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || die "仅支持 macOS"
[[ -f "$JSON_FILE" ]] || die "找不到 $JSON_FILE"
command -v python3 >/dev/null || die "需要 python3"

if [[ ! -d "/Applications/Raycast.app" ]]; then
  die "未检测到 /Applications/Raycast.app。请先安装 Raycast：https://www.raycast.com/"
fi

# 从 import JSON 取第一条，编码为官方 deeplink 查询参数
IMPORT_URL="$(
  python3 - "$JSON_FILE" <<'PY'
import json, sys, urllib.parse
path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    items = json.load(f)
if not isinstance(items, list) or not items:
    raise SystemExit("import JSON 必须是非空数组")
item = items[0]
payload = {
    "title": item["title"],
    "prompt": item["prompt"],
    "creativity": item.get("creativity", "low"),
    "icon": item.get("icon", "stars"),
    "model": item.get("model", "openai-gpt-4o-mini"),
}
if "{selection}" not in payload["prompt"]:
    raise SystemExit("prompt 必须包含 {selection}")
qs = "prompts=" + urllib.parse.quote(json.dumps(payload, ensure_ascii=False), safe="")
print("raycast://prompts/import?" + qs)
PY
)"

# 同时把 Prompt 原文拷到剪贴板，导入失败时可手工粘贴
if [[ -f "$PROMPT_FILE" ]]; then
  pbcopy < "$PROMPT_FILE"
  CLIP_MSG="已复制 Prompt 到剪贴板（导入失败时可手工 Create AI Command）"
else
  CLIP_MSG="未找到 prompt 文本文件，跳过剪贴板"
fi

echo "==> 打开 Raycast 导入链接…"
echo "    $CLIP_MSG"
open "$IMPORT_URL"

cat <<'EOF'

下一步（你在 Raycast 弹窗里点一下）：
1. 确认导入「口语转Agent任务单」
2. Search AI Commands → 选中该命令 → Edit
3. Output Behavior 设为 Replace Selected Text（deeplink 无法写入此项）
4. Creativity 保持 Low；模型可按账号可用模型改
5. （可选）⌘K → Record Hotkey

用法：Cursor 输入框写口语 → 全选 → 跑「口语转Agent任务单」→ 再发给 Agent

若 deeplink 无反应：Raycast → Import AI Commands → 选仓库里
  raycast/口语转Agent任务单.import.json
EOF
