---
name: wiki-ask
description: From inside any repo (or the wiki itself), answer a question by searching the LLM wiki — grep + read the markdown vault, then synthesize a cited answer. Read-only pull; never edits the wiki. The mirror of wiki-push (push=deposit source, ask=retrieve knowledge). Use when the user says "위키에 물어봐", "위키에서 찾아줘", "위키에 뭐라고 돼있어", "위키 찾아봐", "wiki-ask", "ask the wiki", or asks a factual question that the accumulated wiki likely already answers (past decisions, project status, domain notes).
argument-hint: "[--wiki <path>] <question>"
---

# wiki-ask — answer from the LLM wiki (read-only pull)

Goal: turn the accumulated LLM wiki into an on-demand answer surface. Search the markdown vault for
what's relevant, read it, and give a **cited, honest answer** in the user's language — then stop. This is the
"pull" half of the wiki: `wiki-push` deposits knowledge, `wiki-ask` retrieves it.

## Retrieval path
The content lives as markdown files in the vault; retrieve it with `rg` (ripgrep) + Read. There are **no vector
embeddings** — matching is keyword-based, so phrasing matters (see Korean-keyword caveat below).

## Operating principles
- **Respond in the user's language** (Korean → answer in Korean), regardless of this file's language.
- **Evidence only — cite everything.** Every claim comes from a page you actually read. Cite the source page as
  `[[slug]]` and, where load-bearing, quote the exact line. Never invent a wiki answer.
- **Distinguish wiki-knowledge from your own.** If the answer is NOT in the wiki, say "위키엔 없음" plainly. You may
  then answer from general knowledge — but label it as such, don't pass it off as "from the wiki".
- **Surface staleness (trust-but-verify).** The wiki is a *claim about the past*. If the answering page has an
  `updated:` / as-of / "정보 기준" date, state it. For volatile facts (status, versions, "current" anything), add
  a one-line caveat that the live repo/reality wins if it disagrees.
- **Read-only.** Never write, edit, or delete anything in the wiki. No `sources/` deposit (that's `wiki-push`).

## Steps

### 1. Resolve the target wiki
- Default `~/llm-wiki`; override with `--wiki <path>` or env `LLM_WIKI`.
- Confirm it exists and is this wiki schema (its `CLAUDE.md` mentions "LLM Wiki"). If not, stop and say so.
- This skill works from any repo, **including the wiki repo itself**.

### 2. Search the vault (the retrieval strategy)
Search in this order; stop early once you have enough to answer well:

1. **Catalog first — `index.md`.** It lists every page grouped by `projects/<space>` · `topics/<space>` · `notes` ·
   `_cross`, each with a one-line summary. This is the fastest way to find the right space/slug and often answers
   "does the wiki even cover this?" in one read.
2. **Grep the curated pages.** `rg -i -l "<term>" projects topics lessons synthesis notes *.md` over the vault root. Match against both
   frontmatter (title, tags) and body. Prefer curated pages over `sources/` (raw, verbose) for the first pass.
3. **Pick the right page type for the question:**
   - "지금 상태 / 현황 / 다음 할 일" → the space's **`<prefix>-status.md`** (STATUS rollup) or `*-overview`.
   - "X 어떻게 결정됐나 / 왜 이렇게 됐나" → **`log.md`** (append-only decision history) + the space's `*-timeline` /
     `*-decision` pages. `log.md` is often the fastest path to a decision's rationale and when it changed.
   - concept / domain knowledge → `topics/<space>/`.
   - 「이런 실수 전에 있었나 / 다른 프로젝트에서 배운 것」 → **`lessons.md`** → `lessons/_<주제>.md` → 교훈 페이지. 교훈의 `## 배운 곳` 이 그 사례가 난 프로젝트 페이지로 이어진다.
   - 여러 프로젝트에 걸친 사건 → `synthesis/`.
4. **Fall back to `sources/`** only if the curated pages lack the detail — it holds raw snapshots/meeting notes.

**Korean-keyword caveat (no embeddings).** A single failed keyword ≠ "not in the wiki". Korean synonyms and
Korean/English mixing defeat literal matching. Try 2–3 phrasings before concluding absence (e.g. 로그인 → 인증 → auth;
비용 → 요금 → 단가 → cost). If a concept is clearly present under different words, follow it.

### 3. Read the top hits
Read the 1–5 most relevant pages fully enough to answer — not just the grep snippet. Follow `[[wikilinks]]` when the
answer spans pages (e.g. overview → timeline for the full story).

### 4. Answer — cited, honest, staleness-aware
Output, in the user's language:
- **The answer first**, directly. Lead with the conclusion, not a search log.
- **Citations**: `[[slug]]` for each page used; quote the decisive line where it matters.
- **As-of / confidence**: if the answering page is dated or a STATUS with a "정보 기준" line, state it and — for
  volatile facts — add "위키 기준이며, 최신 repo/현실과 다르면 그쪽이 맞음".
- **If not found**: say "위키엔 없음" (and where you *did* look), then optionally answer from general knowledge
  clearly labeled as such. If it's a project that *should* be tracked, suggest `/wiki-push` from that repo.

## Scope boundary
Pull only. `wiki-ask` reads and synthesizes; it never changes the wiki. To add knowledge use `/wiki-push` (from a
project) or the wiki's own ingest workflow.
