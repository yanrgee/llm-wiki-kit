---
name: wiki-push
description: From inside any project repo, capture what is currently KNOWN about THIS project (identity, tech stack, architecture, what is verified vs unverified, decisions and why, open questions) and deposit it as an immutable raw source into the LLM wiki's sources/ dir, then stop — the wiki's own launchd watcher ingests it into projects/<name>/ on the next cycle. Use when the user says "이 프로젝트 위키에 정리해줘", "wiki-push", "프로젝트 스냅샷 위키에 넣어줘", "push this project to the wiki", "wiki 에 소스로 넣어줘". Deposits source only — never edits wiki pages/index/log. Project-agnostic; runs in any repo except the wiki itself. NOT for knowledge that isn't about this repo (research, tool writeups, domain notes) — that's wiki-push-source.
argument-hint: "[--wiki <path>] [focus...]"
---

# wiki-push — snapshot the current project into the LLM wiki (as a source)

Goal: turn the project you're standing in into a clean, self-contained **raw source** and drop it into the
LLM wiki's `sources/` tree — then get out of the way. The wiki owns everything downstream
(decision → `projects/<name>/` page → `index.md` → `log.md`); this skill only **supplies the source**.

This is the "raw source supply" step of the wiki's 3-layer model (sources → intake/ingest → pages), automated per project.

## Why full snapshot (not delta)
Each run captures **everything currently known**, not a diff.

> ⚠️ "전체"는 **지금 아는 것 전부**라는 뜻이지 **현재 상태를 통째로 덤프하라**는 뜻이 아니다. 이 둘을 혼동하면
> 스냅샷이 로그가 된다. 커버리지는 넓게, 내용은 지속되는 지식으로 — step 4 의 표 참고.

Rationale:
- Delta needs a reliable "last snapshot" pointer per project/per machine — fragile, and silently wrong when it drifts.
- The wiki already does multi-page reconciliation on ingest: give it the full picture and *it* computes what
  changed vs the existing page. Delta happens **inside the wiki**, not in this skill.
- A full snapshot is self-contained and matches the immutable-source principle; a delta file is meaningless without its base.
- Simpler skill: no state file to corrupt.

How change history surfaces (e.g. tech stack changes between runs): both dated snapshots are preserved immutably in
`sources/`; `log.md` (append-only) records each ingest; the project page's `updated:` bumps and its git diff shows the
exact text change; the current page always reflects latest. This skill just keeps feeding accurate dated snapshots.

## Operating principles
- **Respond in the user's language** (Korean → answer in Korean), regardless of this file's language.
- **Evidence only — never invent.** Every claim in the snapshot must come from a real file, git, or a config you read.
  If something is unknown (no README, no tests, unclear purpose), write "불명" / omit it — do NOT fabricate purpose,
  status, or a fake roadmap. A thin honest snapshot beats a padded fictional one.
- **Deposit source, then STOP.** Write exactly one file under the wiki's `sources/`. NEVER touch the wiki's pages,
  `index.md`, `log.md`, `intake/`, or `inbox.md` — the ingest pipeline does that. (This is the wiki schema's §5.3 "본체·index·log 미터치" boundary for anything you don't ingest yourself.)
- **Immutable sources.** Never overwrite or edit an existing snapshot file. New state → new dated file.

## Steps

### 1. Resolve the target wiki
- Default: `~/llm-wiki`. Override with `--wiki <path>` or env `LLM_WIKI`.
- Verify it exists, is a git repo, and its `CLAUDE.md` is the LLM wiki schema (grep for "LLM Wiki"). If not, stop and tell the user.
- **Guard:** if the current working directory *is* the wiki repo, refuse — there's nothing to snapshot. Tell the user to run this from a project repo.

### 2. Identify the current project (the cwd repo)
Gather, from git + filesystem (do not guess):
- `name`: basename of the git remote URL if present, else the repo's top-level dir name.
- `project-slug`: **목적지를 정하는 값** — wiki `sources/<slug>/` 폴더이자 `suggested_space: <slug>` 가 된다. 아래 우선순위로 결정하고, **runs 간에 안정적**이어야 한 프로젝트의 스냅샷이 한곳에 모인다.
  1. **선언 우선 (authoritative).** 이 repo — cwd 가 git repo 가 아닌 멀티-repo 워크스페이스면 그 **워크스페이스 루트** — 의 `CLAUDE.md`/`AGENTS.md` 에 `wiki-space: <store>:projects/<slug>` 선언이 있으면 **그 `<slug>` 를 그대로 쓴다.** 이 선언이 목적지의 **정본**이다 — slug 을 다시 추측하지 말 것.
  2. 선언이 없으면 `name` 의 kebab-case (URL/filename friendly).
  3. 선언도 없고 git repo 도 아니면 **추측하지 말고 사용자에게 물어라** — 잘못 찍으면 없는 space 를 가리켜 ingest 가 엉뚱한 space 를 새로 열거나 hold 로 뺀다.
- `remote`, `branch` (`git branch --show-current`), `head` (`git rev-parse --short HEAD`), and HEAD commit date.
- Whether the tree is dirty (`git status --short`) — note WIP, don't block on it.
- **Ownership / vendored-clone guard:** compare the remote owner to the target wiki's remote owner (`git -C <wiki> remote get-url origin` → the owner is yours). If this repo's remote owner is **different** (an upstream clone, a fork of someone else's project, a tutorial repo you cloned), it likely isn't *your* project knowledge — **stop and confirm with the user before depositing** ("이건 <owner> 의 repo 를 클론한 것 같다 — 그래도 위키에 넣을까?"). No remote at all is fine (local project); proceed.

### 3. Detect the previous snapshot (for continuity, not for delta computation)
- Look for `<wiki>/sources/<project-slug>/snapshot_*.md`. If any exist, take the most recent by filename date.
- Record its date + SHA to cite as `previous_snapshot` in this snapshot's metadata, and note 1–3 headline changes since
  (stack changed? major new dirs? branch/status shift?) as a short pointer. Keep the snapshot itself FULL and
  self-contained — the pointer just helps the wiki LLM promote real changes (esp. stack/architecture) into the page's
  decision/history narrative.
- **Collision:** if a file for today's date + current SHA already exists, there's been no new commit since the last
  snapshot. Tell the user "변경 없음 (마지막 스냅샷 이후 새 커밋 없음)" and ask before writing a time-suffixed duplicate. Never overwrite.

### 4. Capture the full snapshot (read real evidence)

> **무엇을 담는 문서인가 — 사건이 아니라 지식.** 스냅샷은 *"그동안 무슨 일이 있었나"* 를 적는 곳이 아니라
> *"이 프로젝트에 대해 지금 무엇을 아는가, 그리고 왜 그런가"* 를 적는 곳이다. 같은 사실이라도 전자는 몇 주면
> 쓸모없어지고 후자는 계속 유효하다.
>
> | ❌ 사건으로 쓰면 | ✅ 지식으로 쓰면 |
> |---|---|
> | "커밋 15건, +300-40. 인증 모듈 구현" | "인증은 서버 세션 대신 토큰 — 세션 저장소를 두지 않기로 했고, 그 대신 만료를 짧게 가져간다" |
> | "테스트 150→170개로 증가" | "테스트는 170개, 커버리지 게이트 없음 — 숫자는 늘지만 무엇이 안 덮였는지는 아무도 모른다" |
>
> **커밋 로그는 입력이지 출력이 아니다.** `git log` 는 읽어서 *어떤 결정이 내려졌는지 추론하는 재료*로만 쓴다.
> 커밋 목록·해시·diff 통계를 스냅샷 본문에 옮겨 적지 말 것 — git 이 이미 갖고 있는 걸 위키가 또 가질 이유가 없다.

Pull from whatever exists — skip sections with no evidence rather than padding:
- **정체성 / 목적**: 1–3 lines — what this project is. Source: README, CLAUDE.md/AGENTS.md, package description.
- **기술 스택**: detect from manifests/config across ecosystems — don't assume web. Check for:
  - web/backend: `package.json`, `pyproject.toml`/`requirements.txt`, `go.mod`, `Cargo.toml`, `Gemfile`, `composer.json`, lockfiles
  - JVM/.NET: `pom.xml`/`build.gradle(.kts)`, `*.csproj`/`*.sln`/`*.slnx`
  - mobile/game: `ProjectSettings/ProjectVersion.txt` (Unity — read the version), `*.uproject` (Unreal), `pubspec.yaml` (Flutter), `app.json`/`app.config.*`/`eas.json`+`App.tsx` (React Native / Expo), `build.gradle`+`AndroidManifest.xml` (Android), `*.xcodeproj`/`*.pbxproj`/`Podfile` (iOS — ignore `Pods/…` which is vendored deps, not the app)
  - infra: `Dockerfile`, `docker-compose.yml`, `*.tf`, `Makefile`
  - **If no manifest matches**, infer from repo structure and file extensions (e.g. `Assets/`+`ProjectSettings/` → Unity; predominant `.cs`/`.swift`/`.kt`/`.py`/`.ipynb`) rather than reporting "unknown stack". Deps may be thin when there's no manifest — that's fine, don't invent them.
  List languages, frameworks, key deps, runtime/build target/infra.
- **아키텍처 / 구조**: top-level layout, entry points, notable modules/services, data stores. Source: dir tree + key file headers + any `docs/architecture`.
  - **Ignore vendored/build/generated dirs** when describing structure: `node_modules`, `Pods`, `.venv`/`venv`, `dist`, `build`, `.next`, `Library`, `target`, `.gradle`, `vendor`. They're noise, not architecture.
  - If the repo has `apps/` or `packages/` (or multiple manifests), it's a **monorepo** — say so and describe each workspace's role/stack, not just the root manifest.
- **검증 상태**: 무엇이 실제로 확인됐고 무엇이 안 됐나 — 테스트·빌드가 존재하는지, (싸게 알 수 있으면) 통과하는지,
  게이트가 있는지. **모르면 *unverified* 로 표시.** 브랜치·커밋·날짜는 위 provenance 블록에 이미 있으므로 본문에
  다시 적지 않는다. WIP·미커밋은 "지금 만지는 중인 영역"이 지식일 때만 한 줄, 아니면 생략.
- **결정과 근거**: from CLAUDE.md/AGENTS.md, `docs/decisions`/ADRs, HANDOFF/STATUS docs, and what the commits *reveal*.
  **각 항목은 "무엇을 그렇게 정했다 + 왜 그 대안을 버렸다" 형태로.** 근거 없는 변경 나열은 빼라 — 왜인지 모르면
  그건 아직 지식이 아니다. If a previous snapshot exists, foreground **결정이 뒤집힌 것**(가장 값진 신호)을 먼저.
  - **When `docs/` is sprawling** (many HANDOFF/STATUS/SESSION/DECISION/PHASE/POC/report files — some projects have dozens): do NOT enumerate them. Pick the **freshest authoritative handoff** by modification time (e.g. the newest `*HANDOFF*`/`*SESSION*`/`*STATE*`/`*NEXT*` at repo root or `docs/`), read that plus 1–2 most-recent decision/report files, and **summarize the load-bearing few**. A snapshot is a current-state digest, not a doc index.
- **열린 결정·미해결 질문**: 아직 **정하지 않은 것**, 근거가 없어 못 정하는 것, 확인이 막혀 있는 것, 서로 모순되는 기록.
  - ⚠️ **작업 목록(TODO·다음 스프린트·진행률)은 담지 않는다.** 일주일이면 틀리고, 세션 연속성은 HANDOFF 의 몫이다
    (위키 스키마 §5.2.1 참고). 여기 담는 건 **몇 달 뒤에도 유효한 미결**이다.
  - 판별법: *"이걸 3개월 뒤에 읽어도 여전히 답이 필요한가?"* → 예면 담고, 아니면 뺀다.
    "인증 방식 A냐 B냐 아직 미정"은 담는다. "다음 주에 로그인 화면 붙이기"는 뺀다.
  - **안 쓰여 있는 로드맵을 지어내지 말 것.** 미결이 없으면 이 섹션을 생략한다.
- **주요 파일·엔트리포인트**: pointers a reader/LLM would need to navigate the repo.
- If a `focus` argument was passed, bias depth toward that area but still capture the whole state.

Body language: **Korean prose, English technical identifiers** (matches wiki conventions). Aim for a tight, skimmable
document, not an exhaustive dump.

### 5. Write the source file (and ONLY this file)
Path: `<wiki>/sources/<project-slug>/snapshot_<YYYY-MM-DD>_<shortsha>.md` (create the `<project-slug>/` dir if needed).

> 🔴 **`sources/` 에는 완성된 파일을 한 번에 옮겨 놓는다 — 거기서 쓰거나 고치지 않는다.** 담당 기기의 ingest 는
> `sources/` 를 감시하거나 주기적으로 훑어 새 파일을 바로 읽는다. 거기에 초안을 쓰고 나중에 고치거나 이름을 바꾸면,
> ingest 는 이미 읽은 옛 내용·옛 이름으로 페이지를 만들고, 그 페이지들은 없는 파일을 출처로 가리킨다.
> - 위키 밖 임시 파일(`mktemp` — 예: `"${TMPDIR:-/tmp}"`)에 끝까지 쓴다. 파일 이름·frontmatter(커밋 SHA 등)까지 최종 값으로 정한다.
> - 그다음 `mv <임시 파일> <wiki>/sources/<최종 경로>` 한 번으로 옮기고, 바로 커밋 단계로 간다.
> - `sources/` 에 놓인 뒤에는 고치지도, 이름을 바꾸지도, 지우지도 않는다. 틀린 게 있으면 사용자에게 알리고 새 파일로 넣는다.

Start with a YAML provenance block, then the snapshot body. The block gives the wiki's ingest decision the metadata it
needs (title/date/source), preventing a "메타데이터 부족" hold:

```yaml
---
snapshot_of: <project name>
project_slug: <project-slug>
repo: <local path>
remote: <remote URL or _none>
branch: <branch>
commit: <short sha>
snapshot_date: <YYYY-MM-DD>
previous_snapshot: <prior filename or _none>
suggested_namespace: projects
suggested_space: <project-slug>
captured_by: wiki-push
---

# <project name> — 프로젝트 스냅샷 (<YYYY-MM-DD>)

## 정체성 / 목적
...
## 기술 스택
...
## 아키텍처 / 구조
...
## 검증 상태
...
## 결정과 근거
...
## 열린 결정·미해결 질문
...
## 주요 파일·엔트리포인트
...
```

> 섹션은 **증거가 있는 것만** 쓴다. 빈 칸을 채우려고 내용을 만들어내면 이 스킬이 다시 로그가 된다 —
> 칸이 있다는 것 자체가 채우라는 압력이 되므로, 쓸 게 없으면 **섹션째 생략**하는 게 정답이다.

> **섹션을 더 만들면 제목은 주제나 결론 문장이다.** 「🔴 이번에 얻은 가장 큰 것」·「두 번째로 큰 것」·「이번 세션」처럼
> 순서나 시점으로 제목을 달지 않는다 — 그러면 스냅샷이 세션 보고서가 되고, 위키 페이지도 그 모양을 따라 일기가 된다.
> ✅ `## 재시도는 멱등 키 없이 켜면 중복 처리가 난다` ❌ `## 🔴 이번에 얻은 가장 큰 것`
>
> **실제로 잘못됐던 것은 그렇다고 분명히 적는다** — 버그, 조용히 건너뛴 검사, 사람이 헷갈린 화면, 리뷰가 잡은 결함, 되돌린 결정.
> 「무엇이 잘못됐었나 → 어떻게 드러났나 → 무엇으로 막았나」 모양으로. 위키는 **실패 기록이 있는 것만** 다른 프로젝트용 교훈으로
> 올린다(위키 `CLAUDE.md` §5.2.2) — 좋은 설계를 골랐다는 기록만으로는 교훈이 안 된다.

Get the date with `date +%Y-%m-%d`; on a same-day+SHA collision use a time suffix only after asking (step 3).

### 6. Persist so the wiki can see it — then stop

In the Wiki repository (`<path>` = the new source's path relative to the Wiki root):

**Publish check** — exactly one unpublished commit, and it only adds `<path>`:
`[ "$(git rev-list --count origin/main..HEAD)" = 1 ] && [ "$(git diff-tree -r --no-commit-id --name-status HEAD)" = "$(printf 'A\t%s' '<path>')" ]`
Comparing `origin/main..HEAD` end to end is not enough: change → revert → add source shows only `<path>`, yet the push publishes all three commits, including the reverted content.

1. Preflight. `git branch --show-current` must be `main` — the ingest machine reads only `origin/main`. Run `git fetch -q`; if `git rev-list --count origin/main..HEAD` is not 0, stop and ask, because pushing would publish those commits too. The one exception is this source's own earlier commit from a retried run (the publish check passes). Leave other staged or unstaged changes untouched.
2. Commit only the new file: `git add -- <path> && git commit -m "wiki: snapshot source for <project-slug> @<sha>" -- <path>`. Without `-- <path>` on the commit, anything already staged goes in with it.
3. Run the publish check; if it passes, `git push origin main`. If rejected because the remote moved, run `git pull --rebase origin main` once — name `origin main` explicitly, because a bare `git pull` follows whatever upstream the branch tracks and can rebase onto another branch. On conflict, stop and report. Before pushing again, run the publish check again; if it fails, stop and ask.
4. Confirm delivery by content, not just path: `git fetch -q && [ "$(git rev-parse origin/main:<path>)" = "$(git hash-object -- <path>)" ]`. Only this proves the ingest machine will receive this file — `nothing to commit`, a successful push, or the path existing on the remote (possibly with other content) does not.

In the report, state one of three: delivered (step 4 passed), committed but not on `origin/main`, or written but not committed. Do not run ingestion, delete the ingest lock, or edit pages — only the machine named in `.scripts/ingest-host` ingests. If the file is not picked up, point the user to 「트러블슈팅」 in `.docs/operations.md`.

### 7. Report
Tell the user concisely:
- Source path written + what was captured (sections present, stack, head).
- Previous-snapshot delta headline (if any).
- That the wiki will auto-ingest on its next cycle → expect a new/updated `projects/<slug>/` page (a brand-new project
  may **hold** as an intake card the first time — that's normal; triage it once and later snapshots go confident).
- **If auto-ingest doesn't run** (nothing appears after a few cycles): say so and point to 「트러블슈팅」 in `.docs/operations.md`. Do not delete the lock or run ingest from here.

## 능동 실행 — 언제 스스로 wiki-push 하나 (auto-save)

이 스킬은 사용자가 부르지 않아도, **의미있는 진전이 생긴 순간 AI 가 스스로** 실행할 수 있다
(판단은 기계가 못 정하고 AI 가 맥락에서 한다). **위키 추적 중인 프로젝트**
(`sources/<slug>/` 에 스냅샷이 이미 있는 프로젝트)에서, 아래에 해당하면 **묻지 말고 실행**:

- 기능·모듈을 **완성**했을 때
- **아키텍처·기술 선택**을 결정했을 때 (스택 변경·설계 확정)
- **블로커**가 생기거나 풀렸을 때
- **단계·상태가 바뀌었을 때** (예: 개발 → 배포, phase 전환)

**아닌 것 (실행 안 함):** 작업 중간(리팩터·미완성 상태)·포맷팅/린트·탐색성 삽질·사소한 수정.
매 커밋마다가 아니라 **의미있는 지점만**. 같은 상태 중복 스냅샷 금지(step 3 의 같은 날짜+SHA collision guard 가 이중 방어).

### ⏱️ 빈도 상한 — 프로젝트당 반나절 1회

위 기준을 만족해도 **한 프로젝트에 오전(00~12시) 1회, 오후(12~24시) 1회**를 넘지 않는다.

**판정법 (상태 파일 불필요 — 파일이 곧 증거):** `<wiki>/sources/<project-slug>/snapshot_<오늘>_*.md` 의
mtime 을 보고 지금 반나절 창에 이미 있으면 **이번엔 뜨지 않는다.** 사용자가 명시적으로 `/wiki-push` 를
부른 경우는 상한을 적용하지 않는다 — 이 상한은 **AI 의 능동 실행에만** 걸린다.

**미루는 것이 거의 무손실인 이유:** 스냅샷은 **전체 상태**라, 참았다가 다음 창에 뜨면 그 사이 내용이
그 안에 다 들어온다. 변경분 방식이었다면 건너뛴 사건이 영영 사라지지만 이 구조에선 흡수된다.

⚠️ **다만 완전 무손실은 아니다.** 같은 창 안에서 **결정이 뒤집힌 경우**(A로 정했다가 되돌림) 최종
상태만 남아 뒤집힘 자체가 안 보일 수 있고, 이 위키에서 **뒤집힌 결정은 반복해서 최고 가치 항목**이었다.
프로젝트가 결정 원장(`docs/DECISIONS.md`·ADR 등)을 두고 있으면 step 4 가 그걸 읽어 복원하므로 실질
손실이 작다 — **원장이 없는 프로젝트라면 뒤집힘을 스냅샷 본문에 명시적으로 적어 넘길 것.**

**왜 "N회에 한 번"이 아닌가:** 그건 카운터이고, 카운터는 "N번째라서 뜨는" 무의미한 스냅샷을 만든다.
이 스킬이 처음부터 피한 방식이다(위 "매 커밋마다가 아니라"). 시간 상한은 **무엇이 의미있는지를 다시
정의하지 않고** 비용만 자른다.

**veto 없이 능동 실행해도 안전한 이유:** 이 스킬은 **원본 하나만 `sources/` 에 넣고 멈춘다** — 페이지를 직접
안 고친다. 위키 ingest 가 confident/hold 로 한 번 더 거른다. 그래서 판단이 좀 헐거워도 최악이 "여분 스냅샷 한 장"이라
blast radius 가 작다.

## Notes
- 이 레포가 아니라 범용 지식(리서치·도구 조사·도메인 노트)이면 이 스킬이 아니라 `wiki-push-source` 다 — 여기로 넣으면 `projects/<이 레포>/` 에 갇힌다(실제로 딥리서치가 그렇게 섞였다). 기준: 이 레포가 사라져도 그 지식이 쓸모 있나.
- Pairs with `wiki-ask` — this feeds sources; the ingest pipeline turns them into pages and `wiki-ask` reads them.
- Multi-device safe: dedup is by the `sources/<path>` string in `log.md`, and dated+SHA filenames are unique per state.
- Never snapshots secrets: skip `.env`/credential files' *contents*; it's fine to note "uses env config" without values.
