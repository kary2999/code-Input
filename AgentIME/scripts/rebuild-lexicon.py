#!/usr/bin/env python3
"""Rebuild words.tsv from Rime luna + essay + pypinyin.

Goal: systematic coverage — not example-driven patches.
- Prefer luna_pinyin readings (word-level, handles many polyphones)
- Fall back to pypinyin for essay-only phrases
- Weight from essay frequency when available
- Emit Simplified Chinese only (OpenCC t2s)
- Drop clearly wrong legacy keys; keep legitimate alternate readings
"""
from __future__ import annotations

import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PINYIN = ROOT / "Resources" / "pinyin"
RIME = ROOT / "Resources" / "rime"
OUT = PINYIN / "words.tsv"
BACKUP = PINYIN / "words.tsv.before_full_rebuild"

try:
    from pypinyin import Style, lazy_pinyin
except ImportError:
    print("need pypinyin in AgentIME/.venv", file=sys.stderr)
    sys.exit(1)


def is_cjk_word(s: str) -> bool:
    return bool(s) and all("\u4e00" <= c <= "\u9fff" or c in "〇零" for c in s)


def norm_py(s: str) -> str:
    s = s.strip().lower().replace(" ", "").replace("'", "")
    s = re.sub(r"[^a-z]", "", s)
    return s


def opencc_t2s(text: str) -> str:
    """Batch convert via opencc CLI when available; else identity."""
    return text  # per-line conversion below


def t2s_lines(words: list[str]) -> list[str]:
    opencc = Path("/opt/homebrew/bin/opencc")
    if not opencc.exists():
        opencc = Path("/usr/local/bin/opencc")
    if not opencc.exists():
        return words
    proc = subprocess.run(
        [str(opencc), "-c", "t2s.json"],
        input="\n".join(words),
        text=True,
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        return words
    out = proc.stdout.splitlines()
    if len(out) != len(words):
        return words
    return out


def load_luna() -> dict[str, list[str]]:
    """word -> list of pinyin keys (no spaces)."""
    path = RIME / "luna_pinyin.dict.yaml"
    m: dict[str, list[str]] = defaultdict(list)
    body = False
    for line in path.open(encoding="utf-8"):
        line = line.rstrip("\n")
        if line.strip() == "...":
            body = True
            continue
        if not body or not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        word, py = parts[0], norm_py(parts[1])
        if not word or not py or not is_cjk_word(word):
            continue
        if py not in m[word]:
            m[word].append(py)
    return m


def load_essay() -> dict[str, int]:
    path = RIME / "essay.txt"
    m: dict[str, int] = {}
    for line in path.open(encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) < 2:
            continue
        w, try_wt = parts[0], parts[1]
        if not is_cjk_word(w):
            continue
        try:
            wt = int(float(try_wt))
        except ValueError:
            wt = 1
        m[w] = max(m.get(w, 0), wt)
    return m


def pypinyin_key(word: str) -> str:
    return norm_py("".join(lazy_pinyin(word, style=Style.NORMAL)))


def main() -> None:
    print("==> load luna")
    luna = load_luna()
    print(f"  luna words: {len(luna)}")
    print("==> load essay")
    essay = load_essay()
    print(f"  essay words: {len(essay)}")

    # Union of surface forms
    surfaces = sorted(set(luna) | set(essay))
    print(f"==> t2s {len(surfaces)} surfaces")
    simplified = t2s_lines(surfaces)
    # map original -> hans
    to_hans = dict(zip(surfaces, simplified))

    # Aggregate: hans_word -> {py: weight}
    agg: dict[str, dict[str, int]] = defaultdict(lambda: defaultdict(int))

    for orig in surfaces:
        hans = to_hans.get(orig, orig)
        if not is_cjk_word(hans):
            continue
        base_wt = essay.get(orig, 0) or essay.get(hans, 0) or 100
        pys = list(luna.get(orig, []))
        # also luna under already-simplified form
        for py in luna.get(hans, []):
            if py not in pys:
                pys.append(py)
        if not pys:
            py = pypinyin_key(hans)
            if py:
                pys = [py]
        else:
            # ensure pypinyin reading present as alternate for polyphone gaps
            alt = pypinyin_key(hans)
            if alt and alt not in pys:
                pys.append(alt)

        for i, py in enumerate(pys):
            if not py:
                continue
            # first reading gets full weight; alternates slightly lower
            wt = base_wt if i == 0 else max(1, base_wt // 2)
            if wt > agg[hans][py]:
                agg[hans][py] = wt

    # Merge high-value leftovers from previous words.tsv (correct-key only)
    legacy = PINYIN / "words.tsv"
    if legacy.exists():
        print("==> merge legacy (re-keyed)")
        kept = 0
        for line in legacy.open(encoding="utf-8"):
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            _old_key, word = parts[0], parts[1]
            try:
                wt = int(parts[2]) if len(parts) > 2 else 1
            except ValueError:
                wt = 1
            if not is_cjk_word(word):
                continue
            hans = to_hans.get(word, word)
            # only accept correct/pypinyin or already-known luna keys
            good = set(agg.get(hans, {}))
            py = pypinyin_key(hans)
            if not py:
                continue
            if py not in good and hans not in agg:
                agg[hans][py] = max(agg[hans].get(py, 0), wt)
                kept += 1
            elif py in good:
                if wt > agg[hans][py]:
                    agg[hans][py] = wt
        print(f"  legacy unique added: {kept}")

    rows: list[tuple[str, str, int]] = []
    for word, pys in agg.items():
        for py, wt in pys.items():
            rows.append((py, word, max(1, min(wt, 9_999_999))))
    rows.sort(key=lambda r: (r[0], -r[2], r[1]))

    if OUT.exists() and not BACKUP.exists():
        BACKUP.write_bytes(OUT.read_bytes())
    with OUT.open("w", encoding="utf-8") as f:
        for py, word, wt in rows:
            f.write(f"{py}\t{word}\t{wt}\n")

    # Spot-check: words user never listed — must exist under correct keys
    probes = {
        "尴尬": "ganga",
        "斟酌": "zhenzhuo",
        "斡旋": "woxuan",
        "踌躇": "chouchu",
        "忐忑": "tante",
        "囫囵吞枣": "huluntunzao",
        "醍醐灌顶": "tihuguanding",
        "鞭辟入里": "bianpiruli",
        "部署": "bushu",
        "灰度": "huidu",
        "幂等": "mideng",
        "游标": "youbiao",
        "脱敏": "tuomin",
        "人工智能": "rengongzhineng",
        "机器学习": "jqiixuexi",  # will fix below
        "咖啡": "kafei",
        "微信": "weixin",
        "桎梏": "zhigu",
        "闭塞": "bise",
        "需求": "xuqiu",
    }
    # correct 机器学习
    probes["机器学习"] = "jiqixuexi"

    by = defaultdict(set)
    for py, word, _ in rows:
        by[word].add(py)

    print(f"==> wrote {len(rows)} rows → {OUT}")
    fail = []
    for w, expect in probes.items():
        keys = by.get(w, set())
        ok = expect in keys
        print(f"  {'OK' if ok else 'MISS'} {w}: expect {expect} have {sorted(keys)[:6]}")
        if not ok:
            fail.append(w)
    if fail:
        print("FAIL probes:", fail)
        sys.exit(2)
    print("PROBES PASSED")


if __name__ == "__main__":
    main()
