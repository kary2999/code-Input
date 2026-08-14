# Code 输入法

macOS 系统级中文输入法（菜单栏缩略名 **C**），面向开发与日常中文输入。

- 仓库：https://github.com/kary2999/code-Input
- 协议：MIT
- 系统：macOS 13+（兼容说明见 `AgentIME/docs/COMPAT.md`）

---

## 功能概览

| 能力 | 说明 |
|---|---|
| 全拼 / 简拼 | `nihao` / `nh` → 你好；`zg` → 中国 |
| 大词库 | 约 45 万条（Rime luna + essay 重建） |
| 编程词 / 缩写 | `redis`→Redis，`api`→API，`sm`→什么，`tice`→提测 |
| 选词 | 空格上屏汉字；回车上屏英文原串；↑↓ / 翻页 / 数字键 |
| 无匹配 | 直接显示并可选英文原串（对齐系统简体拼音习惯） |
| 使用频率 | 常选词自动加权置顶（可在偏好里关） |
| Prompt 优化 | 输入 `~` 进入；再按 `~` 或 ⌃⇧S 做纠错/语义优化 |

---

## 安装（推荐流程）

> **铁律**：先删旧再装新；全局只保留一份 `Code.app`（优先系统目录）。不要对 `dist/Code.app` 做 `lsregister`。

```bash
git clone https://github.com/kary2999/code-Input.git
cd code-Input/AgentIME
./scripts/uninstall-ime.sh
./scripts/build.sh
./scripts/install-system.sh   # 需要本机密码，装到 /Library/Input Methods/
# 若无 sudo，可用：./scripts/install-ime.sh（用户目录）
```

然后：

1. **系统设置 → 键盘 → 输入法**，确认只有一个 **Code**
2. 菜单栏切到 **Code（C）**
3. 在备忘录里试：`nihao` 空格 → 你好

启用辅助工具（装完只需跑一次）：

```bash
../dist/bin/enable-code-ime
```

### 卸载

```bash
cd AgentIME && ./scripts/uninstall-ime.sh
```

若「添加输入法」列表里出现多个幽灵 Code：完整卸载 → 清缓存 → **注销重登** → 再只装一份。

---

## 使用说明（中文）

更完整的操作手册见：**[docs/使用说明.md](docs/使用说明.md)**。

### 日常打字

1. 切到 **Code**
2. 输入拼音（全拼或简拼）
3. **空格**或数字键上屏汉字
4. 想保留英文编码：**回车**（与系统简体拼音一致）

### 候选窗快捷键

| 按键 | 作用 |
|---|---|
| `↑` `↓` | 上下选词（到末项再 ↓ 翻页） |
| `=` `.` `]` / PageDown | 下一页 |
| `-` `,` `[` / PageUp | 上一页 |
| `1`–`9` | 上屏对应候选 |
| `Space` | 上屏当前汉字候选 |
| `Return` | 上屏英文原串 |
| `Esc` | 清空编码 |

### 偏好设置

菜单栏输入法图标 → **Code → 偏好设置…**

（第三方输入法无法把开关嵌进「系统设置」。）

可开关：

- 启用 `~` 优化 / L1 纠错 / 语义优化 / 云端 API
- 编程词库
- 按使用频率调序

### Prompt 优化（`~`）

1. 按 `~` 进入优化草稿
2. 输入口语需求
3. 再按 `~` 或 **⌃⇧S** → 纠错 + 结构化/语义优化后上屏  
4. 仅想上屏原文：在草稿里按 **回车**

云端（可选）：

```bash
export AGENTIME_API_KEY=sk-...
```

无 Key 时走本地模板润色。

---

## 开发者

```bash
cd AgentIME
./scripts/build.sh
../dist/bin/agentime pinyin ganga      # 尴尬
../dist/bin/agentime pinyin zhigu      # 桎梏
../dist/bin/agentime pinyin redis
./scripts/compat-check.sh              # 升级 macOS 后
```

重建词库（Rime + essay，非「举例补几条」）：

```bash
cd AgentIME
python3 -m venv .venv && .venv/bin/pip install pypinyin
.venv/bin/python scripts/rebuild-lexicon.py
./scripts/build.sh
```

源码结构：

- `AgentIME/Sources/AgentIMECore` — 引擎、词库、优化
- `AgentIME/Sources/AgentIMEApp` — InputMethodKit 壳
- `AgentIME/Resources/pinyin` — `words.tsv` / `custom.tsv`
- `AgentIME/scripts` — 构建 / 安装 / 词库重建

---

## 附：Raycast 口语改写（可选）

同仓库还提供 Raycast AI Command 模板（不依赖输入法）：

```bash
./scripts/install-raycast-command.sh
```

详见 `raycast/` 目录。
