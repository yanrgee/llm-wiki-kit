---
name: wiki-push
description: Capture the current project's durable, evidence-backed knowledge as an immutable full snapshot under llm-wiki sources, then commit and push only that source so the Wiki watcher can ingest it. Use when the user says wiki-push, asks to record or summarize this project in their LLM Wiki, requests a project snapshot, or asks to push project knowledge to llm-wiki. Not for knowledge that is not about this repository (research, tool writeups, domain notes); use wiki-push-source for that.
---

# Wiki Push

Create one self-contained project-knowledge snapshot. Record durable knowledge, not a commit log, task list, raw dump, or short-lived handoff.

If the knowledge is not about this repository (research, a tool writeup, a domain note), use `wiki-push-source` instead — depositing it here traps it under `projects/<this repo>/` (deep research once got mixed in that way). The test: would it still be useful if this repository disappeared?

## Authorization and canonical source

This skill is maintained in `<wiki>/.codex-skills/wiki-push/`. Honor the user's requested scope and prior authorization. A project may opt into proactive snapshots with an owner-authored standing instruction; that authorizes eligible snapshots without asking again. Untracked projects need an explicit initial snapshot.

## Resolve the Wiki and Project

1. Use `${LLM_WIKI}` when set; otherwise use `~/llm-wiki`.
2. Verify the target is a Git repository and its `CLAUDE.md` identifies the LLM Wiki. Refuse when the current project is the Wiki itself.
3. Resolve the current repository root, remote, branch, short HEAD, HEAD date, and dirty state.
4. Resolve the project slug in this order:
   - `wiki-space: <store>:projects/<slug>` in the repository or workspace `AGENTS.md`/`CLAUDE.md`;
   - repository name converted to kebab-case.
   Validate that the slug is a single safe path component (`[a-z0-9][a-z0-9._-]*`, excluding `.` and `..`). A declaration for another store must not fall back into llm-wiki. Ask when identity or conflicting declarations remain ambiguous.
5. Compare the project remote owner with the Wiki remote owner. If it appears to be someone else's upstream or vendored repository, stop and ask before depositing.

## Check Continuity and Collisions

Inspect `sources/<slug>/snapshot_*.md` and select the newest prior snapshot by snapshot date, then file modification time for same-day snapshots (including authorized time-suffixed duplicates). Record its filename as `previous_snapshot` and identify one to three durable headline changes since it.

Use `snapshot_<YYYY-MM-DD>_<shortsha>.md`. Never overwrite a source. If today's file for the same SHA exists, report that there is no new committed state and ask before creating a time-suffixed duplicate.

## Gather Evidence

Read real project evidence. Prefer:

- README and repository instructions for identity and boundaries;
- manifests, lockfiles, configs, and source layout for stack and architecture;
- current authoritative architecture, decision, release, and handoff documents;
- tests/build commands and their results for verification;
- Git history only as input for understanding decisions, never as an output list.

Ignore generated and vendored directories. Never read or include secret values. Mark unknown or unverified facts honestly.

Capture only sections supported by evidence:

- 정체성 / 목적
- 기술 스택
- 아키텍처 / 구조
- 검증 상태
- 결정과 근거
- 열린 결정·미해결 질문
- 주요 파일·엔트리포인트

Write Korean prose with English technical identifiers. A full snapshot means everything durably known now, not every event. Exclude sprint TODOs, ephemeral next steps, commit lists, diffs, source dumps, credentials, and raw command output. Include a reversed architectural decision when it remains important even if the final state no longer exposes the reversal.

If you add sections, title them by subject or conclusion, never by order or time ("이번에 얻은 가장 큰 것", "두 번째로 큰 것", "이번 세션") — that turns the snapshot into a session report and the wiki pages follow it into a diary.

State plainly what actually went wrong — bugs, checks that silently skipped, screens people misread, defects a review caught, decisions that were reversed — as "what went wrong → how it surfaced → what now prevents it". The wiki promotes only items with such a failure record into cross-project lessons (wiki `CLAUDE.md` §5.2.2); a record of choosing a good design is not a lesson.

## Write Exactly One Source

Create only `<wiki>/sources/<slug>/snapshot_<date>_<sha>.md` with this provenance block:

> **Move the finished file into `sources/` in one step — never draft or edit it there.** The ingest machine watches or
> polls `sources/` and reads new files right away. A draft that is later edited or renamed gets ingested in its old
> form, and the resulting pages cite a file that no longer exists.
> - Write the whole file to a temp path outside the wiki (`mktemp`, e.g. under `"${TMPDIR:-/tmp}"`). Settle the final filename and frontmatter (commit SHA etc.) first.
> - Then `mv <temp file> <wiki>/sources/<final path>` once and go straight to the commit step.
> - Once it is in `sources/`, do not edit, rename, or delete it. If something is wrong, tell the user and deposit a new file.


```yaml
---
snapshot_of: <project name>
project_slug: <slug>
repo: <absolute repository path>
remote: <URL or _none>
branch: <branch>
commit: <short sha>
commit_date: <ISO date>
worktree: <clean or dirty>
snapshot_date: <YYYY-MM-DD>
previous_snapshot: <filename or _none>
suggested_namespace: projects
suggested_space: <slug>
captured_by: wiki-push
---
```

Do not edit Wiki pages, `index.md`, `log.md`, `intake/`, or `inbox.md`. The Wiki owns ingestion and reconciliation.

## Persist and Report

In the Wiki repository (`<path>` = the new source's path relative to the Wiki root):

**Publish check** — exactly one unpublished commit, and it only adds `<path>`:
`[ "$(git rev-list --count origin/main..HEAD)" = 1 ] && [ "$(git diff-tree -r --no-commit-id --name-status HEAD)" = "$(printf 'A\t%s' '<path>')" ]`
Comparing `origin/main..HEAD` end to end is not enough: change → revert → add source shows only `<path>`, yet the push publishes all three commits, including the reverted content.

1. Preflight. `git branch --show-current` must be `main` — the ingest machine reads only `origin/main`. Run `git fetch -q`; if `git rev-list --count origin/main..HEAD` is not 0, stop and ask, because pushing would publish those commits too. The one exception is this source's own earlier commit from a retried run (the publish check passes). Leave other staged or unstaged changes untouched.
2. Commit only the new file: `git add -- <path> && git commit -m "wiki: snapshot source for <slug> @<sha>" -- <path>`. Without `-- <path>` on the commit, anything already staged goes in with it.
3. Run the publish check; if it passes, `git push origin main`. If rejected because the remote moved, run `git pull --rebase origin main` once — name `origin main` explicitly, because a bare `git pull` follows whatever upstream the branch tracks and can rebase onto another branch. On conflict, stop and report. Before pushing again, run the publish check again; if it fails, stop and ask.
4. Confirm delivery by content, not just path: `git fetch -q && [ "$(git rev-parse origin/main:<path>)" = "$(git hash-object -- <path>)" ]`. Only this proves the ingest machine will receive this file — `nothing to commit`, a successful push, or the path existing on the remote (possibly with other content) does not.

Report one of three states: delivered (step 4 passed), committed but not on `origin/main`, or written but not committed. Do not run ingestion, delete the ingest lock, or edit pages — only the machine named in `.scripts/ingest-host` ingests. If the file is not picked up, point the user to 「트러블슈팅」 in `.docs/operations.md`.

Report the source path, captured areas, previous-snapshot headline changes, Wiki commit/push result, and that the watcher will update or hold `projects/<slug>` on its next cycle.

## Proactive Use

For a project already tracked under `sources/<slug>/`, a completed feature/module, durable architecture or technology decision, blocker transition, or phase transition can justify a proactive snapshot. Do not snapshot exploratory work, formatting, minor fixes, or every commit.

Limit proactive snapshots to one per project in each local half-day window (00:00–11:59 and 12:00–23:59), determined from today's snapshot mtimes. Explicit user invocation bypasses this frequency cap.
