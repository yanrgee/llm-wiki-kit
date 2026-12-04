---
name: wiki-push-source
description: Deposit a piece of standalone knowledge — deep research, a tool/library writeup, a domain note, an external article digest — into the LLM wiki as an immutable raw source, then stop. The wiki's own watcher ingests it and decides where it belongs (topics/, notes/, or a synthesis page). Use when the user says "이거 위키에 넣어줘", "위키에 지식 올려줘", "wiki-push-source", "wiki-source-push", "리서치한 거 위키에 넣어", "이 문서 위키에 소스로 넣어줘", or wants knowledge stored that is NOT about one project's codebase. NOT for project snapshots — that's wiki-push, which forces projects/<repo>. Runs anywhere, including inside the wiki repo; needs no git repo.
argument-hint: "[--wiki <path>] [file path | topic]"
---

# wiki-push-source — deposit standalone knowledge into the LLM wiki (as a source)

Goal: take knowledge that stands on its own — not tied to one repo's codebase — and drop it into the
wiki's `sources/` **root** as one immutable file, then get out of the way. The wiki owns everything downstream
(decision → page → `index.md` → `log.md`).

## Why this exists next to `wiki-push`
Both deposit a raw source; they differ in **what the source is about and where it declares it belongs**.

| | `wiki-push` | this skill |
|---|---|---|
| 기준 | cwd 레포의 커밋 하나 | 내용 그 자체 (레포·커밋 무관) |
| 경로 | `sources/<repo-slug>/snapshot_<날짜>_<SHA>.md` | `sources/<slug>_<날짜>.md` (**루트**) |
| 목적지 | `suggested_namespace: projects` 로 **강제** | **선언하지 않음** — ingest 가 정함 |
| 실행 | 명시 요청 또는 AI 가 능동 실행(반나절 1회 상한) | **사용자가 부를 때만** |

🔴 **목적지를 선언하지 않는 것이 이 스킬의 핵심이다.** `projects/` 로 박아 보내면 범용 지식이 한 레포의
칸에 갇힌다(실제 사고: 어느 레포에서 딥리서치를 `wiki-push` 로 올려 `projects/<그 레포>/` 에 섞였다).
`topics` 인지 `notes` 인지를 이 스킬이 정하지 않는 이유도 같다 — **분류는 위키 스키마 §5.1 의 일**이고,
여기서 미리 찍으면 스킬이 위키의 판단을 가로챈다.

## Operating principles
- **Respond in the user's language** (Korean → answer in Korean), regardless of this file's language.
- **Evidence only — never invent.** 모든 문장은 읽은 원문·실행한 명령에서 나온다. 모르면 "불명"이라 쓰거나 뺀다.
- **주장과 실측을 문장 안에서 가른다.** 원문이 제시한 수치는 **그대로 옮기지 말고 계산해 보고**, 어긋나면
  어긋난 대로 적는다. 🩸 실사례: 어떤 도구 소개문이 내건 성능 수치를 같은 문서의 표로
  계산하면 그 절반 남짓이었다. 그 불일치를 적어 둔 것이 그 소스의 가장 큰 값이었다.
  대조 안 한 것은 **"원본 주장, 대조 안 함"** 으로 표시한다.
- **상태를 담지 않는다.** 위키는 갱신 주기가 길어 상태가 오래 거짓으로 남는다. 결정·계약·원리·함정·교훈처럼
  **몇 달 뒤에도 유효한 것**만 담고, 진행률·TODO·"아직 안 함"·버전 카운트는 담지 않는다.
- **자기완결.** 소스는 불변이고 나중에 페이지가 이걸 인용한다 — 원문 URL·인용·전제를 문서 안에 같이 넣어
  파일 하나만 읽어도 뜻이 서게 한다.
- **비밀값 금지.** 토큰·키·자격증명 값은 절대 옮기지 않는다("env 설정을 쓴다"는 서술은 괜찮다).
- **Deposit one file, then STOP.** 위키의 페이지·`index.md`·`log.md`·`intake/`·`inbox.md` 를 **절대** 건드리지
  않는다(스키마 §5.3 경계). ingest 파이프라인이 한다.
- **Immutable sources.** 기존 소스 파일을 덮어쓰거나 고치지 않는다. 새 내용 → 새 파일.
- **능동 실행 없음.** 사용자가 부를 때만 돈다. 그래서 `wiki-push` 의 빈도 상한 같은 장치가 필요 없다.

## Steps

### 1. Resolve the target wiki
- 기본 `~/llm-wiki`. `--wiki <path>` 또는 env `LLM_WIKI` 로 변경.
- 존재하고 git repo 이며 `CLAUDE.md` 가 이 위키 스키마인지 확인(grep "LLM Wiki"). 아니면 멈추고 알린다.
- ⚠️ `wiki-push` 와 달리 **cwd 가 위키 repo 여도 된다** — 넣는 게 cwd 레포에 대한 지식이 아니기 때문.

### 2. Resolve what knowledge is being deposited
우선순위:
1. 인자로 파일 경로를 줬으면 그 파일을 읽어 원본으로 삼는다.
2. 없으면 **이 세션에서 만든 내용**(조사·리서치·정리 결과)을 쓴다.
3. 둘 다 아니고 무엇을 넣을지 불분명하면 **추측하지 말고 사용자에게 묻는다.**

🔴 **이게 프로젝트 지식인지 먼저 판별한다.** 내용이 특정 레포의 코드·아키텍처·검증 상태에 대한 것이면
이 스킬이 아니라 `wiki-push` 다. 그렇게 판단되면 그 사실을 말하고 `wiki-push` 를 권한다.
경계 사례(어느 레포에서 조사했지만 지식 자체는 범용) → **이 스킬이 맞다.** 기준은 *"이 레포가 사라져도
이 지식이 여전히 쓸모 있나"* 다.

### 3. Decide the filename and check collision
- slug = **영어 kebab-case** (위키 §4.1 — title 은 한국어 자유, slug 는 영어). 내용을 가리키는 이름으로:
  `vector-db-comparison`, `http-caching-headers`.
- 🔴 **파일명은 `<slug>_<YYYY-MM-DD>.md` — 날짜를 반드시 붙인다.** 날짜 없이 `<slug>.md` 로 쓰면
  ingest 가 만드는 **페이지 파일명과 똑같아진다**(페이지도 같은 slug 를 쓰므로). 그러면 볼트에 basename 이
  같은 파일이 둘이 되어 `[[slug]]` 가 **어느 쪽을 가리키는지 정해지지 않는다** — Obsidian 백링크·그래프가
  갈라지고, ingest 가 링크마다 경로를 적어 우회해야 한다(실제로 발생했다).
  `wiki-push` 가 `snapshot_<날짜>_<SHA>` 를 쓰는 것과 같은 이유다.
- `<wiki>/sources/<slug>_<YYYY-MM-DD>.md` 가 이미 있으면 **덮지 않는다.** 같은 날 같은 주제를 또 넣어야 하면
  사용자에게 물어 시각 접미사 등 구분되는 이름을 쓴다.

### 4. Write the source file (and ONLY this file)
Path: `<wiki>/sources/<slug>_<YYYY-MM-DD>.md` — **루트에 바로.** 프로젝트 폴더 안에 넣지 않는다(그게 목적지 선언이 된다).
날짜는 `date +%Y-%m-%d` 로 얻는다.

> 🔴 **`sources/` 에는 완성된 파일을 한 번에 옮겨 놓는다 — 거기서 쓰거나 고치지 않는다.** 담당 기기의 ingest 는
> `sources/` 를 감시하거나 주기적으로 훑어 새 파일을 바로 읽는다. 거기에 초안을 쓰고 나중에 고치거나 이름을 바꾸면,
> ingest 는 이미 읽은 옛 내용·옛 이름으로 페이지를 만들고, 그 페이지들은 없는 파일을 출처로 가리킨다.
> - 위키 밖 임시 파일(`mktemp` — 예: `"${TMPDIR:-/tmp}"`)에 끝까지 쓴다. 파일 이름·frontmatter(커밋 SHA 등)까지 최종 값으로 정한다.
> - 그다음 `mv <임시 파일> <wiki>/sources/<최종 경로>` 한 번으로 옮기고, 바로 커밋 단계로 간다.
> - `sources/` 에 놓인 뒤에는 고치지도, 이름을 바꾸지도, 지우지도 않는다. 틀린 게 있으면 사용자에게 알리고 새 파일로 넣는다.


```yaml
---
title: <한국어 제목>
created: <YYYY-MM-DD>          # date +%Y-%m-%d
origin: <URL · 조사 경로 · 어느 세션/레포에서 나왔는지>
captured_by: wiki-push-source
---

# <한국어 제목>

## 한 줄 요약
## 무엇에 관한 것인가 / 왜 중요한가
## 핵심 내용
## 실측 vs 원본 주장          # 수치가 있으면 필수 — 대조 결과와 미대조 항목을 가른다
## 열린 질문·확인 못 한 것
## 출처
```

- 섹션은 **증거가 있는 것만.** 칸을 채우려고 지어내면 이 스킬이 요약기가 아니라 생성기가 된다. 쓸 게 없으면 섹션째 뺀다.
- 본문은 **한국어 산문 + 영어 기술 식별자** (위키 관습).
- ❌ `suggested_namespace` / `suggested_space` 를 **쓰지 않는다.** 예외: 사용자가 목적지를 명시적으로 지정한
  경우에만 그 값을 적는다(그때는 그게 사용자의 결정이다).

### 5. Persist so the wiki can see it — then stop
위키 repo 에서 (`<path>` = 위키 루트 기준 새 소스 경로):

**게시 확인** — 안 올라간 커밋이 정확히 하나이고, 그 커밋은 `<path>` 하나를 추가만 한다:
`[ "$(git rev-list --count origin/main..HEAD)" = 1 ] && [ "$(git diff-tree -r --no-commit-id --name-status HEAD)" = "$(printf 'A\t%s' '<path>')" ]`
`origin/main..HEAD` 를 양 끝으로만 비교하면 안 된다 — 다른 파일 변경 → 되돌리기 → 소스 추가 세 커밋도 `<path>` 하나로
보이지만, 푸시는 되돌리기 전 내용까지 이력으로 게시한다.

1. **사전 확인.** `git branch --show-current` 가 `main` 이어야 한다 — 담당 기기는 `origin/main` 만 받는다.
   `git fetch -q` 뒤 `git rev-list --count origin/main..HEAD` 가 0 이 아니면 **멈추고 묻는다** — 푸시하면 그 커밋들도
   같이 게시된다(같은 소스를 넣다 끊긴 이전 시도의 커밋만 예외 — 위 게시 확인이 통과할 때). 다른 staged·unstaged 변경은 건드리지 않는다.
2. **새 파일만 커밋:** `git add -- <path> && git commit -m "wiki: source <slug> (standalone knowledge)" -- <path>`.
   커밋에 `-- <path>` 가 없으면 이미 staged 돼 있던 다른 변경이 같이 들어간다.
3. 게시 확인을 돌려 통과하면 `git push origin main`. 원격이 앞서 거부되면 `git pull --rebase origin main` 을 한 번 한다 — `origin main` 을
   꼭 적는다. 그냥 `git pull` 은 브랜치가 추적하는 upstream 을 따라가 다른 브랜치 위로 rebase 할 수 있다. 충돌이면
   멈추고 알린다. 다시 푸시하기 전에 위 게시 확인을 다시 돌린다.
   실패하면 멈추고 묻는다.
4. **전달 확인 — 경로가 아니라 내용으로:** `git fetch -q && [ "$(git rev-parse origin/main:<path>)" = "$(git hash-object -- <path>)" ]`.
   담당 기기가 이 파일을 받는다는 증거는 이것뿐이다 — `nothing to commit`·푸시 성공·원격에 같은 경로가 있다는 것
   (내용은 다를 수 있다)만으로는 모른다.
- **직접 ingest 하지 말고, ingest 잠금을 지우지 말고, 위키 페이지·index·log 를 고치지 않는다.** ingest 는
  `.scripts/ingest-host` 의 담당 기기만 한다.

### 6. Report
- 쓴 파일 경로와 담은 것(섹션·핵심 주장·대조 결과).
- **다음에 일어날 일**: ingest 가 확실하면 `topics/<분야>/` 페이지로, 애매하면 `intake/` 카드로 세워 사용자
  결정을 기다린다. ⚠️ **새 분야면 카드가 뜨는 게 정상**이라고 말해 준다 — 실패가 아니라 분류를 사람이 정하는 지점.
  카드 처리법: `intake/<slug>.md` 의 `status: pending` → `approved` (공백·따옴표·대문자 없이 정확히).
- **전달 상태 셋 중 하나를 말한다:** 전달됨(4 통과) · 커밋은 했지만 `origin/main` 에 없음 · 파일만 씀.
- 몇 주기 지나도 안 집어가면 그 사실을 알리고 `.docs/operations.md` 「트러블슈팅」을 가리킨다 — 여기서 잠금을 지우지 않는다.

## Notes
- 형제 스킬: `wiki-push`(프로젝트 스냅샷 넣기) · `wiki-ask`(꺼내기). 이 셋이 넣기 2 / 꺼내기 1 이다.
- Codex 판: `.codex-skills/wiki-push-source/`. 규칙을 바꾸면 그쪽도 같이 고친다.
- 멀티기기 안전: 중복 판정은 `log.md` 의 `sources/<경로>` 문자열 기준이라, 파일명이 고유하면 재수집되지 않는다.
