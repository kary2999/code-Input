# 简体拼音词库（zh-Hans）

`words.tsv` 面向**简体中文输入**，系统重建，不是「用户举例补几条」。

## 生成方式（权威）

```bash
# 需 AgentIME/.venv + pypinyin；可选 Homebrew opencc
./scripts/rebuild-lexicon.py
```

数据源合并：

1. **Rime `luna_pinyin.dict.yaml`** — 词级正确读音（多音字优先）
2. **Rime `essay.txt`** — 大规模词频 / 覆盖面（约 44 万词面）
3. **pypinyin** — essay 有词、luna 无读音时的回退读音
4. OpenCC `t2s`（若本机有）— 简体字形统一

当前规模约 **45 万** 条 `拼音→词`（含合法多音别名）。

打包时由 `scripts/build.sh` 加密为 `words.lex`，**不**把明文 `words.tsv` 打进 App。

`custom.tsv`：编程缩写 / 业务高权词，覆盖同码时优先。
