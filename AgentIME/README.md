# Code — Mac 智能输入法（MIT）

菜单栏缩略名：**C**，全名：**Code**。最低 **macOS 13+**。

- 中文使用手册：[../docs/使用说明.md](../docs/使用说明.md)
- 兼容说明：[docs/COMPAT.md](docs/COMPAT.md)
- 仓库：https://github.com/kary2999/code-Input

## 快速安装

```bash
./scripts/uninstall-ime.sh
./scripts/build.sh
./scripts/install-system.sh   # 或 install-ime.sh
../dist/bin/enable-code-ime   # 只跑一次
```

系统设置 → 键盘 → 输入法 → **Code**。偏好设置在菜单栏 **Code → 偏好设置…**。

## 两种模式

### 1. 正常输入（默认）

- 全拼 / 简拼：`nihao` / `nh` → 你好
- 空格上屏汉字；**回车上屏英文原串**
- 无匹配时候选为首选英文字母本身
- 编程缩写：`redis` / `api` / `tice` 等（偏好里可关）

### 2. Prompt 优化器（`~`）

1. `~` 进入草稿  
2. 再按 `~` 或 ⌃⇧S → L1 + 语义优化上屏  
3. 回车只上屏原文  

可选：`export AGENTIME_API_KEY=...`

## CLI

```bash
./scripts/build.sh
../dist/bin/agentime pinyin nh
../dist/bin/agentime pinyin ganga
../dist/bin/agentime pinyin redis
```

## 词库重建

```bash
.venv/bin/python scripts/rebuild-lexicon.py   # Rime luna + essay ≈ 45 万条
./scripts/build.sh
```

## 目录

- `Sources/AgentIMECore` — 拼音/简拼、词频、L1/L2/L3
- `Sources/AgentIMEApp` — InputMethodKit 壳
- `Resources/pinyin` — `words.tsv` / `custom.tsv`
- `scripts/` — build / install / rebuild-lexicon / doctor
