# Continuous Pinyin Composition Implementation Plan

> **For agentic workers:** Implement task-by-task. Steps use checkbox syntax.

**Goal:** Fix Code IME so long pinyin like `zenmebanli` commits Chinese word-by-word instead of dumping Latin.

**Architecture:** Extend `PinyinEngine` with syllable-greedy word match returning `(candidates, remainder)`. Update `InputController` to commit one word, keep remainder in buffer, never raw-Latin commit.

**Tech Stack:** Swift, InputMethodKit, existing TSV lexicon

---

### Task 1: Engine API + tests

**Files:**
- Modify: `AgentIME/Sources/AgentIMECore/PinyinEngine.swift`
- Create: `AgentIME/Sources/AgentIMECore/PinyinEngine+Compose.swift` (or same file)
- Test via: CLI `agentime pinyin` / small swift test runner

- [ ] Add `ComposeHit` with `word`, `consumedKey`, `remainder`
- [ ] `composeCandidates(for:limit:)` using segmentSyllables + left greedy lexicon lookup
- [ ] Keep `candidates(for:)` delegating to compose for display compatibility
- [ ] Verify `zenmebanli` → 怎么 + remainder `banli`

### Task 2: InputController

**Files:**
- Modify: `AgentIME/Sources/AgentIMEApp/InputController.swift`

- [ ] `commitPinyinSelection` uses remainder; never `word = pinyin` Latin dump
- [ ] Space/number with empty PY candidates: no-op keep composing
- [ ] Marked text shows remaining pinyin only (normal mode)

### Task 3: Build + install

- [ ] `./scripts/build.sh` and install to `/Library/Input Methods` if present
- [ ] Smoke CLI: `agentime pinyin zenmebanli`
