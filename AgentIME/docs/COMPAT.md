<!-- [skill: go-team-standards · 兼容说明] Code 输入法 macOS 兼容矩阵 -->
# Code IME — macOS 兼容说明

## 支持范围（v0.3）

| 项目 | 策略 |
|---|---|
| 最低系统 | **macOS 13.0**（Ventura） |
| 已声明适配窗口 | **13 – 26**（大版本升级后需跑 `compat-check` 冒烟） |
| CPU | **arm64 + x86_64**（能编则打 universal；编不出 x86_64 则仅 host） |
| 输入法框架 | Apple **InputMethodKit**（目前唯一官方入口） |
| 沙盒 | **开启**（`Code.entitlements`） |
| 连接名 | `com.agentime.inputmethod.Code_Connection`（= BundleID + `_Connection`） |
| 新系统内存 | `UIDesignRequiresCompatibility=true`（缓解 26+ NSWindow 压力；Apple 可能撤） |
| 分发 | 本机 ad-hoc 签名；**未做** Apple Notarization（换机/干净系统可能被 Gatekeeper 拦） |

## 升级系统后怎么做

```bash
cd AgentIME
./scripts/build.sh
./scripts/compat-check.sh
./scripts/install-ime.sh
# 注销重登 → 系统设置添加 Code（在「简体中文」下）
```

冒烟：`nh` / `srf` / `~帮我看下redis锁` + Enter。

## 风险（诚实）

- IMK 是遗留框架，大版本可能改内部 XPC/Legacy 路径；**升级不等于自动挂**，但要重装+冒烟。
- 无公证：适合自用；对外分发需 Developer ID + notarize。
- `UIDesignRequiresCompatibility` 是临时缓解，不是长期 API 承诺。

## 本版兼容改动清单

1. `LSMinimumSystemVersion=13.0`
2. Sandbox entitlements + 正确 Connection 名
3. `ComponentInputModeDict`（系统设置可发现）
4. Universal 构建尝试（lipo）
5. `UIDesignRequiresCompatibility`
6. 运行时 `CodeCompat` 日志与候选窗更积极 hide（15+）
7. `scripts/compat-check.sh`
