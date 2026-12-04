---
name: wiki-push-source
description: Deposit one piece of standalone knowledge — deep research, a tool/library writeup, a domain note, an external article digest — into llm-wiki as an immutable source at the sources/ root, then commit and push only that file so the Wiki watcher can ingest it and decide where it belongs. Use when the user says wiki-push-source, wiki-source-push, "이거 위키에 넣어줘", "위키에 지식 올려줘", "리서치한 거 위키에 넣어", or wants knowledge stored that is not about one project's codebase. Not for project snapshots; use wiki-push for those.
---

# Wiki Push Source

Deposit one self-contained source of standalone knowledge, then stop. The Wiki owns everything downstream (decision → page → `index.md` → `log.md`).

## How this differs from wiki-push

| | `wiki-push` | `wiki-push-source` |
|---|---|---|
| Basis | one commit of the current repository | the content itself (no repository or commit) |
| Path | `sources/<slug>/snapshot_<date>_<sha>.md` | `sources/<slug>_<date>.md` at the **root** |
| Destination | forced `suggested_namespace: projects` | **not declared** — the Wiki decides |
| Trigger | explicit or proactive (half-day cap) | **explicit user request only** |

Do not declare a destination. Sending general knowledge to `projects/` traps it inside one repository's space (this happened when deep research was deposited with `wiki-push`). Choosing `topics` vs `notes` is the Wiki schema's decision (§5.1), not this skill's.

## Canonical source

This skill is maintained in `<wiki>/.codex-skills/wiki-push-source/`. The Claude counterpart is `<wiki>/.skills/wiki-push-source/`; keep the two consistent when rules change.

## Rules

- Evidence only. Every sentence comes from a document read or a command run. Write "불명" or omit what is unknown.
- Separate claims from measurements. Recompute numbers the original presents; when they disagree, record the disagreement (a tool writeup once claimed a speedup its own table did not support). Mark anything not cross-checked as "원본 주장, 대조 안 함".
- No state. Keep only what stays true for months — decisions, contracts, principles, pitfalls, lessons. Exclude progress, TODOs, "not done yet", version counts.
- Self-contained. Include source URLs, quotes, and premises so the file alone carries its meaning.
- Never include secret values.
- Write exactly one file. Do not edit Wiki pages, `index.md`, `log.md`, `intake/`, or `inbox.md`. Never overwrite or modify an existing source.

## Resolve the Wiki

Use `${LLM_WIKI}` when set; otherwise use `~/llm-wiki`. Verify it is a Git repository and its `CLAUDE.md` identifies the LLM Wiki. Unlike `wiki-push`, running inside the Wiki repository is allowed — the content is not about the current repository.

## Resolve the Content

1. A file path argument → read that file as the original.
2. Otherwise → use what this session produced (research, investigation, summary).
3. Neither and unclear → ask; do not guess.

First decide whether this is project knowledge. If it is about one repository's code, architecture, or verification state, say so and recommend `wiki-push`. Borderline case (researched inside some repository, but the knowledge is general) → this skill. The test: would this knowledge still be useful if that repository disappeared?

## Filename and Collision

- slug: English kebab-case naming the content (e.g. `vector-db-comparison`, `http-caching-headers`).
- Filename: `<slug>_<YYYY-MM-DD>.md` from `date +%Y-%m-%d`. The date is required: without it the source shares a basename with the page ingest creates, and `[[slug]]` no longer resolves to one file (this has happened).
- If the file already exists, do not overwrite it. Ask before using a distinguishing suffix for a second same-day deposit.

## Write the Source

Create only `<wiki>/sources/<slug>_<YYYY-MM-DD>.md`:

> **Move the finished file into `sources/` in one step — never draft or edit it there.** The ingest machine watches or
> polls `sources/` and reads new files right away. A draft that is later edited or renamed gets ingested in its old
> form, and the resulting pages cite a file that no longer exists.
> - Write the whole file to a temp path outside the wiki (`mktemp`, e.g. under `"${TMPDIR:-/tmp}"`). Settle the final filename and frontmatter (commit SHA etc.) first.
> - Then `mv <temp file> <wiki>/sources/<final path>` once and go straight to the commit step.
> - Once it is in `sources/`, do not edit, rename, or delete it. If something is wrong, tell the user and deposit a new file.


```markdown
---
title: <Korean title>
created: <YYYY-MM-DD>
origin: <URL · research path · which session/repository it came from>
captured_by: wiki-push-source
---

# <Korean title>

## 한 줄 요약
## 무엇에 관한 것인가 / 왜 중요한가
## 핵심 내용
## 실측 vs 원본 주장
## 열린 질문·확인 못 한 것
## 출처
```

- Include only sections with evidence; drop empty ones. `실측 vs 원본 주장` is required when the content has numbers.
- Korean prose with English technical identifiers.
- Do not write `suggested_namespace` / `suggested_space` unless the user explicitly named a destination.

## Persist and Report

In the Wiki repository (`<path>` = the new source's path relative to the Wiki root):

**Publish check** — exactly one unpublished commit, and it only adds `<path>`:
`[ "$(git rev-list --count origin/main..HEAD)" = 1 ] && [ "$(git diff-tree -r --no-commit-id --name-status HEAD)" = "$(printf 'A\t%s' '<path>')" ]`
Comparing `origin/main..HEAD` end to end is not enough: change → revert → add source shows only `<path>`, yet the push publishes all three commits, including the reverted content.

1. Preflight. `git branch --show-current` must be `main` — the ingest machine reads only `origin/main`. Run `git fetch -q`; if `git rev-list --count origin/main..HEAD` is not 0, stop and ask, because pushing would publish those commits too. The one exception is this source's own earlier commit from a retried run (the publish check passes). Leave other staged or unstaged changes untouched.
2. Commit only the new file: `git add -- <path> && git commit -m "wiki: source <slug> (standalone knowledge)" -- <path>`. Without `-- <path>` on the commit, anything already staged goes in with it.
3. Run the publish check; if it passes, `git push origin main`. If rejected because the remote moved, run `git pull --rebase origin main` once — name `origin main` explicitly, because a bare `git pull` follows whatever upstream the branch tracks and can rebase onto another branch. On conflict, stop and report. Before pushing again, run the publish check again; if it fails, stop and ask.
4. Confirm delivery by content, not just path: `git fetch -q && [ "$(git rev-parse origin/main:<path>)" = "$(git hash-object -- <path>)" ]`. Only this proves the ingest machine will receive this file — `nothing to commit`, a successful push, or the path existing on the remote (possibly with other content) does not.

Report one of three states: delivered (step 4 passed), committed but not on `origin/main`, or written but not committed. Do not run ingestion, delete the ingest lock, or edit pages — only the machine named in `.scripts/ingest-host` ingests. If the file is not picked up, point the user to 「트러블슈팅」 in `.docs/operations.md`.

Then tell the user what it contains (sections, key claims, cross-check results) and what happens next: a confident ingest becomes a `topics/` or `notes/` page; an ambiguous one becomes an `intake/<slug>.md` card. A card is expected for a new field — the user approves it by setting `status: pending` to `status: approved` exactly.
