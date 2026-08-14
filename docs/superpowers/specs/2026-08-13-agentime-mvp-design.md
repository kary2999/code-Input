<!-- [skill: go-team-standards · 技术方案] AgentIME Mac 智能输入法 1h MVP -->
# AgentIME — 1 小时 MVP 设计（已锁定）

## 目标

macOS 系统输入法：在当前输入框内完成 AI 分级优化，不唤起外挂 App。

## 协议

- 本仓库代码：**MIT**（闭源商用友好）
- 引擎可选依赖：**librime BSD-3**（本 MVP 先不强制链接，预留接口）
- 禁止把 GPL 前端（鼠须管/Vertick）拷进产品

## 三级

1. **L1 纠错**：本地词典/规则，默认开
2. **L2 结构化**：显式热键，OpenAI-compatible API（env），口语→Agent 任务单
3. **L3 常用句**：本地 JSON 模糊匹配展开

## 1h 范围

- 可安装的 InputMethodKit `.app`
- 拼音/拉丁缓冲 → 候选（L1/L3）→ 上屏
- `⌃⇧S` 触发 L2 替换当前缓冲
- `agentime demo` CLI 证明三级逻辑（免注销也能验）

## 非目标（本小时不做）

- 完整 librime 词库体验
- App Store 上架 / 公证
- 云端同步用户语料
