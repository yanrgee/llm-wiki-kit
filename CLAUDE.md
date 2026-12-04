---
name: LLM wiki schema (CORE)
description: LLM wiki 운영 매뉴얼 — Karpathy 3-layer + 3-namespace + adaptive intake/ingest. 항상 로드되는 핵심 규약. 디테일은 .docs/.
---

# LLM Wiki — Schema (CORE)

LLM wiki의 운영 매뉴얼. LLM(Claude)과 사용자가 공유하는 단일 source of truth.
본문은 한국어, 기술 식별자(namespace·space·slug·category·tag)는 영어로 통일.

> **이 문서는 매 ingest 호출마다 cwd 자동 로드됩니다.** 깊은 디테일은 `.docs/`:
> - `.docs/workflows.md` — triage / query / lint / delete-mode 상세
> - `.docs/operations.md` — 사용자 단축어 / 여러 기기 운용 / 자동화
> 필요시 LLM 이 Read 로 로드. dot-prefix 라 Obsidian 그래프에는 비표시 — 사용자는 Finder/터미널.

---

## 1. 목적

Karpathy의 LLM Wiki 모델(<https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f>)을 다음 3가지 용도로 통합:

1. **Project / engineering memory** — 활성 스코프 있는 작업 (제품, 코드베이스, 이니셔티브)의 결정·디버깅·패턴
2. **Domain knowledge** — 한 분야를 따라 적층하는 개념·source 요약·synthesis
3. **Personal knowledge base** — 분류 모호하거나 단편적 노트

핵심 원칙: 매번 다시 도출하지 말고 **지식을 페이지로 적층(compound)**.
사람이 하는 일: 원자료 큐레이션, 방향 지시, 좋은 질문, **모호한 항목 triage**.
LLM이 하는 일: 요약·교차참조·일관성 유지·다중 페이지 갱신·**자가 분류 (confident/hold)**.

---

## 2. 3-Layer 구조 (Karpathy)

```
sources/                 ← Raw, immutable 원본
   ↓
intake/                  ← 보류 buffer (사용자 triage 대기)
   ↓
wiki pages               ← LLM 생성 (projects · topics · notes · lessons · synthesis)
   ├─ projects/<name>/    활성 스코프 있는 작업
   ├─ topics/<name>/      도메인 지식
   ├─ notes/              단편·미분류 노트
   ├─ lessons/            다른 프로젝트에서도 쓰는 교훈 (§5.2.2)
   └─ synthesis/          여러 프로젝트를 가로지르는 합성
   ↓
CLAUDE.md (this file)    ← schema·관습·워크플로우
```

---

## 3. 파일 레이아웃

```
/CLAUDE.md            ← 이 schema (CORE)
/.docs/               ← 디테일 (Obsidian 무시, LLM 필요시 Read)
/index.md             ← 자동 카탈로그
/log.md               ← append-only 운영 로그
/.archive/             ← 재구축 전 로그 등 보관 (dot-prefix, Obsidian 무시)
/inbox.md             ← 자동 생성 — intake 대기열 한눈에
/sources/             ← 원본 (불변)
/intake/              ← 보류 카드 (status: pending|approved|ingested|rejected)
/intake/.archive/     ← ingested 처리된 카드 (Obsidian 무시)
/projects/<name>/<slug>.md   ← 활성 작업·이니셔티브 (결정·디버깅·패턴 위주)
/topics/<name>/<slug>.md     ← 도메인 지식 (concept·source 요약·synthesis 위주)
/notes/<slug>.md             ← 단편·미분류·1회성 노트
/lessons.md                  ← 교훈 목록 (한 줄 = 교훈 하나, 주제별 묶음) — ingest 가 매번 통째로 읽는다
/lessons/<slug>.md           ← 교훈 페이지 (프로젝트를 가로질러 쓰이는 지식, §5.2.2)
/synthesis/<slug>.md         ← 여러 프로젝트를 가로지르는 합성 (원리 하나로 줄면 교훈으로)

/.deleted/<slug>.md          ← archive 모드 삭제분 (dot-prefix, Obsidian 무시)
/.obsidian/, /.state/        ← Obsidian 설정·ingest 실행 상태 (건드리지 말 것)
/.scripts/                   ← ingest 스크립트·검사 스크립트
```

> **루트에는 시스템 파일만 둔다** — `CLAUDE.md` · `index.md` · `log.md` · `inbox.md` · `lessons.md`. 스크립트와 규칙이 이 경로를 쓴다. 내용 페이지는 전부 폴더 안에 있다.

### 어디에 둘지 빠른 결정표

| 들어오는 자료                                  | namespace                     |
| ---------------------------------------------- | ----------------------------- |
| 진행 중 제품·코드베이스·이니셔티브 관련 메모   | `projects/<name>/`            |
| 한 분야를 계속 쌓아갈 개념·논문·이론           | `topics/<name>/`              |
| 분류 애매한 단편·1회성·아직 도메인 미정         | `notes/`                      |
| 여러 프로젝트 가로지르는 합성·개관             | `synthesis/`                  |

LLM 이 §5.1 decision 에서 namespace + space 를 결정. 모호하면 hold.

---

## 4. 페이지 관습

### 4.1 Slug
- **slug = URL/파일명 친화 영어 식별자** (kebab-case)
- title 은 한국어 자유, slug 는 영어 kebab-case
  - 예: title `캐시 무효화 — 언제 지우고 언제 둘까`, slug `cache-invalidation-timing`
- 한 번 정한 slug 는 **영구 보존이 원칙** (참조 안정성). 변경 시 모든 `[[wikilink]]` 동기화.
- 파일명 = `<slug>.md`. Wikilink = `[[<slug>]]`.

### 4.2 Frontmatter (필수)

```yaml
---
title: 한국어 제목
slug: english-slug
created: YYYY-MM-DD
updated: YYYY-MM-DD
namespace: projects | topics | notes | lessons | _cross
space: <name>            # namespace=projects/topics 일 때 폴더명. notes/_cross 면 _none
category: concept | source | synthesis | decision | pattern | debugging | environment | note
tags: [tag1, tag2]
sources:                        # 인용한 원본 (선택) — 아래 ⚠️ 형식 규칙 필수
  - "[[source-file-name]]"
  - "[[another-source]]"
superseded_by:                  # supersede 된 페이지만 (선택)
  - "[[new-slug]]"
---
```

#### ⚠️ `title:` 에 콜론이 들어가면 큰따옴표로 감싼다

한국어 제목은 `설치 가이드: 맥·윈도우` 처럼 **콜론+공백**을 자주 쓰는데, YAML 은 그걸 새 키의 시작으로 읽어 **frontmatter 전체가 파싱 실패**한다. 결과는 wikilink 인라인 사고와 같다 — Obsidian 이 속성 대신 생글자를 쏟아낸다. 파일을 열기 전까지 안 보인다.

```yaml
title: "설치 가이드: 맥·윈도우·리눅스에서 처음 실행하기"
```

콜론뿐 아니라 값이 `#` `&` `*` `[` `{` `|` `>` 로 **시작**하거나 `: ` 를 포함하면 같은 처리를 한다. 판정 명령:

```bash
python3 -c "import yaml,sys,pathlib
for p in pathlib.Path('.').rglob('*.md'):
    sp=str(p)
    if sp.startswith(('.state/','.obsidian/','.git/','.deleted/','sources/')): continue
    s=p.read_text(encoding='utf-8')
    if not s.startswith('---\n'): continue
    try: yaml.safe_load(s.split('---',2)[1])
    except Exception as e: print(sp,'|',str(e).split(chr(10))[0])"
```

#### ⚠️ frontmatter 안의 wikilink 는 반드시 `- "[[...]]"` 블록으로

`sources:` `superseded_by:` `related:` 처럼 **값이 wikilink 인 키는 인라인으로 쓰면 안 된다.** YAML 에서 `[` 는 리스트 시작 기호이기 때문이다.

| 쓰면 안 되는 것 | 실제 파싱 결과 |
| --- | --- |
| `sources: [[a]]` | `[['a']]` — 리스트 안의 리스트. Obsidian 이 타입을 모르고 `?` 를 붙인다. **링크가 아니라서 백링크·그래프에 안 잡힌다** |
| `sources: [[a]], [[b]]` | **ParserError** — `[...]` 뒤의 쉼표가 문법 오류. frontmatter 전체가 파싱 실패해 화면에 생글자로 쏟아진다 |

올바른 형태는 **블록 시퀀스 + 큰따옴표** 하나뿐이다. 소스가 하나여도 동일하다.

```yaml
sources:
  - "[[snapshot_2026-01-01_abc1234]]"
```

### 4.3 Category × Namespace 배치 가이드

| category    | 자연스러운 namespace                         |
| ----------- | -------------------------------------------- |
| concept     | `topics/`                                    |
| source      | `topics/` (또는 관련 project)                 |
| synthesis   | `topics/`, `projects/`, 또는 `synthesis/`    |
| decision    | `projects/`                                  |
| pattern     | `projects/` 또는 `topics/`                   |
| debugging   | `projects/`                                  |
| environment | `projects/`, `notes/`                        |
| note        | `notes/`                                     |

→ 강제 아님. 가이드. 모호하면 hold.

### 4.4 본문
- 한국어. 기술 용어·코드·식별자는 원어.
- 교차 참조: `[[page-slug]]` (Obsidian wikilink). namespace 다른 페이지도 slug unique 면 그대로 OK.
- 800줄 초과 시 lint 분할 권고.

### 4.5 프로젝트 페이지는 주제로 짜고, 제목은 결정·교훈으로 쓴다

- 섹션 제목(`##`, `###`)은 **무엇을 정했나 / 무엇을 알았나**를 말하는 문장이다. 무슨 일이 있었나가 아니다.
  - ❌ `## 1. 이름 표기가 정해졌다` → ✅ `## 화면에는 레포 슬러그가 아니라 제품명을 쓴다`
- **날짜·커밋 SHA·차수를 섹션 제목에 넣지 않는다.** 스냅샷 하나를 섹션 하나로 뒤에 붙이지 말 것 — 새 스냅샷의 내용은 **그 주제를 다루는 기존 섹션에 합친다.** 날짜·출처는 본문 괄호 `(YYYY-MM-DD)` 로만.
- 결정이 뒤집히면 **옛 문장을 덮어쓰고** `버린 대안:` 한 줄로 이전 선택과 버린 이유를 남긴다. 「§H3 의 후속」 같은 이어붙이기 참조를 만들지 않는다.
- 추적 과정 이야기(「세 세션에 걸쳐 쫓았다」)는 쓰지 않는다. 남길 값어치가 있는 건 **버린 대안과 그 이유**뿐이다.
- 페이지는 주제 단위다. 새 스냅샷 내용이 기존 페이지 주제에 들어가면 새 페이지를 만들지 말고 그 페이지를 고친다.

---

## 5. 워크플로우 (CORE)

### 5.1 Decision (ingest 첫 단계, 항상 수행)

새 source 또는 approved 가 아닌 intake 카드 처리 시 LLM 은 **반드시 먼저 결정 헤더** 출력.

```yaml
decision: confident | hold
reason: <한 줄>
proposed_namespace: projects | topics | notes | _cross
proposed_space: <name>     # _cross/notes 면 _none
proposed_category: ...
proposed_slug: ...
ambiguities: [...]         # hold 일 때만
```

#### Hold 발동 기준 (1개라도 해당하면 hold)

1. namespace 가 둘 이상 그럴듯 (예: `projects/X` 도 `topics/Y` 도 가능)
2. 매칭되는 space 가 없거나 2개 이상 후보가 비슷하게 그럴듯
3. 새로운 도메인 (인접 topic/project 0개)
4. 기존 주장과 **모순** — 출처가 다른 두 주장이 부딪힐 때다. **같은 프로젝트의 새 스냅샷이 자기 이전 결정을 뒤집은 것은 모순이 아니라 갱신이다** — hold 하지 말고 §4.5 대로 덮어쓰고 `버린 대안:` 을 남긴다.
5. 1 source 가 여러 namespace/space 에 걸침
6. 본문이 너무 짧거나 메타데이터(제목·작성자·날짜) 부족
7. category 가 §4.3 어디에도 잘 안 맞음
8. LLM 자체 판단 — 위에 안 들어가도 confident 가 아닌 모든 경우

### 5.2 Full Ingest (decision: confident 일 때)

1. 페이지 작성: §3 layout 의 namespace+space 위치에 `<slug>.md`
2. 영향받는 concept/synthesis 갱신·생성 (다중 페이지 패스)
2.5. **교훈 층 갱신** — §5.2.2. 모든 소스에 대해 수행한다.
3. **STATUS 갱신** — ingest 대상이 `projects/<space>/` 면 그 space 의 `<space-prefix>-status.md` 를 생성·갱신 (§5.2.1). 반영할 것은 **정보 기준일 · 확인된 것 · 미더운 정도(미검증·열린 결정)** 뿐이다. 작업 진척이나 다음 할 일은 **반영하지 않는다.** topics/notes/_cross 는 대상 아님.
4. `index.md` 갱신 (STATUS 는 해당 space 섹션 **최상단**에 둔다). 항목은 **한 줄** — §6 의 길이 규칙을 지킬 것.
5. `log.md` append:
   ```
   ## YYYY-MM-DD ingest | <title>
   - sources/<원본 상대경로>          ← dedup 기준, 반드시 한 줄씩
   - new: [[slug]] (projects/X/) | updated: [[other-slug]] [[X-status]]
   ```

#### 5.2.1 STATUS 롤업 페이지 (projects/ 전용)

각 `projects/<space>/` 는 **읽는 법 한 장** `<space-prefix>-status.md` 를 가진다 (category=synthesis).

**목적: 이 space 의 지식을 어디까지 믿어도 되는지 알려준다.** 무엇이 확인됐고, 무엇이 안 미더우며, 어느 시점 기준인지, 그리고 상세는 어디에 있는지. 이 space 에 처음 들어오는 사람·질의의 **진입점**이다.

> ⚠️ **"지금 상태 브리핑"이 아니다.** 세션을 시작할 때 현황 한 장을 자동으로 읽어 주는 용도로 쓰면, 위키 갱신은 수동인데 읽기만 자동이라 낡은 상태가 최신처럼 공급된다. 브리핑 양식을 그대로 두면 STATUS 가 한 장을 넘게 자라고, "다음 할 일" 칸을 채우려고 스냅샷이 시점성 내용을 실어 나른다. 그래서 성격을 **신뢰도 안내**로 둔다.
>
> **지금 상태는 위키가 아니라 repo 실물과 핸드오프 문서가 정본이다.** STATUS 는 그걸 대신하지 않는다 — 어긋날 때 **repo 가 이긴다**는 사실을 알려주는 게 STATUS 의 일이다.

**철칙 — 요약만, 새 사실 금지.** STATUS 의 모든 내용은 그 space 의 상세 페이지에서 나오고 그리로 링크한다. STATUS 에서 처음 등장하는 사실이 있으면 안 됨(그건 상세 페이지에 먼저 써야 함).

**필수 요소:**
- frontmatter 바로 아래 **정보 기준일** — 어느 스냅샷/회의/ingest 기준인지 + "이후 미갱신, repo 실물과 대조할 것(어긋나면 repo 승)" 경고. 위키는 늘 마일스톤 시점 스냅샷이라 낡아 있는 게 정상이고, 이 한 줄이 그걸 안전하게 만든다.
- 섹션 4개:
  1. **한 줄 정체** — 이 프로젝트가 무엇인가 (현황이 아니라 정체)
  2. **확인된 것** — 실측·실증으로 뒷받침되는 핵심 사실. 근거 페이지 링크 필수
  3. **미더운 정도** — 미검증·추정·모순·접근 불가 항목, 그리고 **열린 결정·미해결 질문**. 읽는 쪽이 조심할 지점
  4. **상세 페이지 지도** — 무엇을 알고 싶으면 어디로
- 프로젝트 성격에 맞게 가감하되 **"다음 할 일"·"지금 단계" 류의 작업 목록은 넣지 않는다.** 그건 소멸성이고 핸드오프 문서의 몫이다. 열린 **결정·질문**은 몇 달이 지나도 유효하므로 3번에 남긴다.
- **길이 상한 — 본문 80줄 · 8,000자** (frontmatter 제외). 넘으면 내용을 상세 페이지로 밀어내고 링크만 남긴다 — 통째로 읽히는 1장이므로. 줄 수만 세면 한 항목이 수백 자짜리 문단이 되어 상한이 뜻을 잃는다 — **한 항목은 두세 문장 + 상세 링크**다. 넘었는지는 ingest 스크립트가 매 런 재서 프롬프트에 「STATUS 축약 지시」로 넣는다 — 지시를 받으면 소스 처리 뒤 줄인다. (검사 경고가 로그에만 남던 동안 ingest 가 덧붙이기만 해 상한을 넘고도 계속 자란 일이 있었다.)

**근거 없으면 만들지 않음.** space 에 신호(스냅샷·타임라인·실측)가 없고 참조 사전(glossary)만 있으면 STATUS 를 지어내지 말 것 — wiki-push 스냅샷이 들어온 뒤 생성.

#### 5.2.2 교훈 층 — 다른 프로젝트에서도 쓰는 지식

프로젝트 페이지는 「이 프로젝트가 무엇을 정했나」다. 그 안에서 **다른 프로젝트가 같은 실수를 피하는 데 쓸 수 있는 것**은 교훈 층으로 올린다. 교훈 층은 사람이 읽는 창고이자, 다음 ingest 가 대조하는 목록이다.

**절차 (소스마다):**
1. 소스에서 교훈 후보를 고른다. **둘 다 통과해야 교훈이다:**
   - ⓐ **실패 기록이 있다.** 이 프로젝트에서 실제로 뭔가 잘못됐거나 잘못될 뻔한 기록 — 버그, 조용히 건너뛴 검사, 사람이 헷갈린 화면, 리뷰가 잡은 결함, 되돌린 결정. **좋은 설계를 골랐다는 기록만으로는 교훈이 아니다** — 그건 프로젝트 페이지의 결정이다. 흔한 모범 사례(오래 걸리는 작업은 폴링 등)를 따랐다는 것도 교훈이 아니다.
   - ⓑ **옮겨 쓸 수 있다.** 프로젝트 이름·내부 용어(스크립트명·모듈번호·차수·레포 경로)를 지워도 문장이 성립하고, 다른 프로젝트 사람이 읽고 행동을 바꿀 수 있다.
   - 제품 이름·화면 낱말 선택 같은 **그 프로젝트의 결정 자체는 교훈이 아니다.**
   - **외부 시스템·규정·API 가 어떻게 동작하나에 대한 사실은 교훈이 아니라 지식이다** (예: 어떤 API 의 「최신」이 무엇을 뜻하나). `topics/<name>/` 페이지로 보낸다.
     - **사실과 교훈이 한 사건에서 같이 나오면 서로 잇는다.** 같은 소스에서 `topics/` 페이지와 교훈을 둘 다 쓰거나 고쳤으면, 교훈의 `## 관련 지식` 에 그 topic 을, topic 페이지 끝의 `## 관련 교훈` 에 그 교훈을 링크한다. 보내는 곳을 가르는 규칙이 잇는 것까지 막으면, 교훈과 지식이 프로젝트 페이지를 거쳐서만 간접적으로 이어져 그래프에서 두 덩어리로 떨어진다.
     - `topics/` 페이지에는 **소스에 있는 것만** 쓴다. 모델이 아는 일반 지식을 보태야 하면 그 문장 끝에 `(소스 밖 — 확인 안 됨)` 을 붙인다 — 읽는 쪽이 출처 있는 사실과 구별할 수 있어야 한다. (재구축 때 표시 없이 섞여 들어온 사례가 있었다.)
   - **교훈은 원리 단위다.** 같은 원리에서 나온 구체 규칙 여러 개를 따로 만들지 않는다. 새로 만들기 전에 기존 교훈의 **다른 얼굴**이 아닌지 먼저 보고, 그렇다면 `배운 곳` 에 더한다.
2. `lessons.md` 를 **통째로** 읽는다. **다른 프로젝트 페이지를 뒤져 대조하지 않는다** — 대조는 이 목록으로만 한다.
3. 같은 교훈이 있으면 → 그 `lessons/<slug>.md` 의 `## 배운 곳` 에 한 줄 더한다. 본문은 새 측면이 있을 때만 보탠다. 핵심 주장을 바꾸지 않는다. 같은 프로젝트가 이미 배운 곳에 있어도, 다른 페이지·다른 사례면 한 줄 더한다.
4. 없으면 → 새 `lessons/<slug>.md` 를 만들고 `lessons.md` 의 알맞은 주제 묶음에 한 줄 더한다. 맞는 묶음이 없으면 새 묶음을 연다. **사례가 하나여도 만든다** — 증거의 세기는 `배운 곳` 줄 수가 보여준다.

**교훈 페이지 양식:**

```markdown
---
title: "<교훈 한 문장>"
slug: <english-kebab-slug>
created: YYYY-MM-DD
updated: YYYY-MM-DD
namespace: lessons
space: _none
category: pattern
subject: <lessons.md 의 주제 묶음 이름>
tags: [...]
---

# <교훈 한 문장>

## 무엇이 일어나나
프로젝트 말 없이. 어떤 조건에서 무엇이 잘못되나.

## 어떻게 피하나 · 어떻게 알아채나

## 배운 곳
- [[<프로젝트 페이지 slug>]] ⟦<그 페이지 본문에서 글자 그대로 복사한 한두 문장>⟧

## 관련 지식
- [[<topics 페이지 slug>]] — <이 교훈과 어떻게 이어지나 한 줄>
```

`## 관련 지식` 은 이 교훈을 이해하거나 피하는 데 필요한 **외부 시스템 사실**(`topics/`)이 있을 때만 쓴다. 없으면 섹션째 생략한다.

**`배운 곳` 인용 규칙 (기계가 검사한다):** `⟦ ⟧` 안에는 ⓐ 의 **실패를 말하는 문장**을 넣는다. 그 문장은 링크한 프로젝트 페이지에 **글자 그대로 있는 문장**이어야 한다. 요약·의역 금지. ingest 뒤에 스크립트가 확인하고, 없으면 실패로 기록한다. 인용할 문장이 프로젝트 페이지에 없으면 먼저 프로젝트 페이지에 쓰고 인용한다.

**프로젝트 페이지 문장을 고치면 인용도 같이 고친다.** §4.5 대로 옛 문장을 덮어쓰면, 그 문장을 `⟦ ⟧` 로 인용하던 교훈의 `배운 곳` 이 원문과 어긋난다. 프로젝트 페이지를 고치기 전에 `lessons/` 에서 `[[<그 페이지 slug>]]` 가 든 `배운 곳` 줄을 찾아(Grep), 고치는 문장이 인용돼 있으면 인용을 새 문장으로 바꾼다. 새 문장이 더는 실패를 말하지 않으면(고쳐졌다는 뜻이면) 인용을 과거형 문장 — 무엇이 잘못됐었나 — 으로 바꾸고, 그 문장이 프로젝트 페이지에 남아 있게 한다.

**`lessons.md` 양식:**

```markdown
# 교훈 목록

## <주제>
- [[<lesson-slug>]] — <교훈 한 문장, 120자 이내>
```

`index.md` 에는 `lessons/` 페이지를 넣지 않는다 — `lessons.md` 가 그 목록이다.

**교훈 목록이 커지면 — 주제별로 나눈다.**

`lessons.md` 는 매 ingest 마다 **통째로 읽어 「이미 있는 교훈인가」를 판단하는** 파일이다. 길어지면 중간을 대충 읽어 기존 교훈을 놓치고 중복이 생긴다. 그래서 커지면 두 층으로 나눈다. **언제 나눌지는 ingest 스크립트가 줄 수를 재서 프롬프트로 지시한다** — 스스로 판단해서 나누지 않는다.

- **나누기 전 (한 장):** 위 양식 그대로. 교훈 줄이 전부 `lessons.md` 에 있다.
- **나눈 뒤 (두 층):**
  - `lessons.md` = 주제 목록만. `## 주제` 아래 `- [[_<subject-slug>]] — <이 주제에 무엇이 모이나 한 줄>`.
  - `lessons/_<subject-slug>.md` = 그 주제의 교훈 줄 목록. 양식은 나누기 전 `lessons.md` 의 교훈 줄과 같다 (`- [[<lesson-slug>]] — <한 문장>`). 파일 이름의 `_` 는 교훈 페이지와 구별하는 표시다.
    - **frontmatter 필수** (§8 — frontmatter 없는 페이지 금지). 목록 파일도 페이지다:
      ```yaml
      ---
      title: "교훈 목록 — <주제>"
      slug: _<subject-slug>
      created: YYYY-MM-DD
      updated: YYYY-MM-DD
      namespace: lessons
      space: _none
      category: synthesis
      subject: <주제>
      tags: [lesson-index]
      ---
      ```
      이미 있는 목록 파일에 frontmatter 가 없으면, 그 파일을 고칠 때 같이 붙인다.
- **나눈 뒤 대조 절차:** `lessons.md` 를 통째로 읽고 → 맞을 법한 주제를 **두세 개** 골라 그 목록을 통째로 읽는다. 하나만 보지 않는다 — 같은 원리가 주제 경계에 걸쳐 다른 묶음에 들어가 있는 일이 흔하다. 새 교훈은 가장 맞는 주제 목록에 한 줄 더하고, 맞는 주제가 없으면 `lessons.md` 에 주제 한 줄 + 새 목록 파일을 만든다.
- **나누라는 지시를 받으면 (한 번만):** 지금 `lessons.md` 의 `## 주제` 묶음마다 `lessons/_<subject-slug>.md` 를 만들어 **교훈 줄을 글자 그대로 옮긴다.** 한 줄도 빠뜨리거나 고치지 않는다. 그다음 `lessons.md` 를 주제 목록으로 바꾼다. (첫 분할 때) 교훈 페이지의 `subject:` 는 건드리지 않는다. 옮긴 뒤 스크립트가 「모든 교훈 페이지가 목록에 정확히 한 번씩 있나」를 기계로 확인한다.
- **주제 목록 하나가 커지면 — 그 주제를 둘로 나눈다.** 나눈 뒤에도 교훈은 주제 목록에 계속 쌓이고, 목록 하나가 길어지면 같은 문제(중간을 대충 읽고 중복을 만듦)가 그 목록에서 다시 생긴다. 스크립트가 주제 목록마다 교훈 줄 수를 재서 기준을 넘은 목록을 지시한다. 지시를 받으면 소스를 처리하기 **전에**:
  1. 그 목록의 교훈 줄을 **원리에 따라** 두 묶음으로 가른다 (예: 「검증·가드」 → 「가드가 조용히 안 도는 일」 / 「검사가 엉뚱한 것을 재는 일」). 기계적으로 반씩 자르지 않는다.
  2. **옛 목록 파일은 지우지 않고 한쪽 묶음으로 덮어쓴다** (ingest 에는 파일을 지우는 도구가 없다). 그 파일의 frontmatter `title`·`subject` 를 그 묶음의 주제로 고치고, 교훈 줄은 그 묶음 것만 **글자 그대로** 남긴다. 나머지 묶음은 새 `lessons/_<new-slug>.md` 를 만들어 **글자 그대로** 옮기고 위 frontmatter 를 붙인다. 한 줄도 빠뜨리거나 고치지 않는다.
  3. `lessons.md` 에서 그 주제 줄의 설명을 덮어쓴 묶음에 맞게 고치고, 새 주제 줄을 하나 더한다.
  4. (주제 분할 때) 교훈 페이지의 `subject:` 를 그 교훈이 들어간 목록의 주제 이름으로 맞춘다 — 스크립트가 대조한다.
  옮긴 뒤 스크립트가 「모든 교훈 페이지가 목록에 정확히 한 번씩 있나」와 끊긴 링크를 기계로 확인한다.

### 5.3 Hold (decision: hold 일 때)

1. `intake/<proposed_slug>.md` 작성:
   ```yaml
   ---
   title: ...
   slug: ...
   status: pending
   source: sources/<원본>
   suggested_namespace: ...
   suggested_space: ...
   suggested_category: ...
   suggested_tags: [...]
   created: YYYY-MM-DD
   ---

   ## 요약 (LLM 자동)
   ## 추측 근거
   ## Ambiguities
   ## 사용자 결정
   ```
2. **본체·index.md·log.md 절대 미터치**.
3. 스크립트가 `inbox.md` 갱신 + macOS 알림.

### 5.4 Triage / 5.5 Query / 5.6 Lint
요약: triage = 사용자가 intake 카드 frontmatter 편집 (status: approved|rejected) → 다음 사이클 자동 처리.
**상세 절차는 `.docs/workflows.md` 참고.**

### 5.7 Delete / Supersede

3 모드: **supersede** (역사 보존) / **archive** (`.deleted/` 이동, dot-prefix) / **hard** (`git rm`).
**모드별 상세는 `.docs/workflows.md` §5.7.**

#### ⚠️ 원자성 — 한 패스에 끝낼 것 (CORE 안전)
삭제는 다음 4단계를 **한 동작으로** 묶어 끝까지. 단계 사이에 Obsidian 이 stale wikilink 를 보고 vault root 에 0-byte placeholder 를 자동 생성할 위험이 있음.
1. 파일 삭제 (`git rm` 또는 `.deleted/` 로 이동)
2. `index.md` 에서 해당 항목 즉시 제거
3. `log.md` append (op = delete | archive | supersede)
4. `git add . && commit && push`

수동 삭제 시도 같은 원칙 — 4단계 다 끝나기 전에는 Obsidian 으로 돌아가지 말 것.

---

## 6. index.md 형식

namespace + space 별 그룹 카탈로그.

```markdown
# LLM Wiki — Index
_Last updated: YYYY-MM-DD_

## projects/<name>
- [[slug]] — 한 줄 요약

## topics/<name>
- [[slug]] — 한 줄 요약

## notes
- [[slug]] — 한 줄 요약

## _cross (synthesis)
- [[slug]] — 한 줄 요약
```

빈 namespace/space 항목 생략 OK.

#### ⚠️ 항목은 진짜로 한 줄 — 상한 120자

`index.md` 는 **매 ingest 마다 통째로 읽고 고치는 파일**이다. 항목이 길어지면 그 비용이 모든 사이클에 붙는다. "한 줄 요약"이라고만 적어 두면 숫자가 없어 지켜지지 않고, 항목 하나가 수백 자로 자란다.

- **항목 하나 = 120자 이내.** 슬러그 뒤에 "무엇에 관한 페이지인지" 한 문장. 그게 전부다.
- **색인은 찾아가는 장치지 요약 장치가 아니다.** 수치·근거·경고·변경 이력은 **페이지 안에** 쓴다. 색인에서 처음 등장하는 사실이 있으면 안 된다(§5.2.1 STATUS 의 철칙과 같은 이유).
- STATUS 항목만 예외적으로 조금 길어도 되나 **200자를 넘기지 않는다.**

---

## 7. log.md 형식

append-only. 과거 항목 수정·삭제 금지.

**예외 — 전체 재구축 때만, 오너가 직접 새로 시작한다.** ingest 는 어떤 경우에도 로그를 새로 시작하거나 과거 항목을 고치지 않는다 — 스크립트가 ingest 뒤에 「옛 내용이 그대로 앞에 남았나」를 검사한다. 모든 소스를 다시 ingest 해 페이지를 통째로 새로 만들면, 옛 로그는 사라진 페이지 이름을 수백 개 가리키게 된다(Obsidian 그래프에 유령 점 덩어리로 뜬다). 그때는 옛 로그를 `.archive/log-before-rebuild.md` 로 옮겨 보관하고, 재구축 로그로 새로 시작한다. 새 로그에도 모든 소스 경로가 `- sources/…` 줄로 있어야 한다 — 그게 중복 방지 기준이다.

```markdown
## YYYY-MM-DD <op> | <title or slug>
- sources/<상대경로>      (ingest 만)
- 영향 페이지·결정 1-3줄
```

`<op>` ∈ `setup | ingest | hold | triage | query | lint | refactor | supersede | archive | delete`

---

## 8. 금지·주의사항

- ❌ `.state/` `.obsidian/` 하위 임의 변경
- ❌ `sources/` 내 파일 수정·삭제 (테스트 외)
- ❌ slug 변경 시 cross-link 미동기화
- ❌ frontmatter 없는 페이지 (특히 namespace/space)
- ❌ **decision: hold 인데 본체/index/log 를 건드림**
- ❌ **decision 헤더 없이 ingest 시작**
- ❌ 동일 source 중복 ingest (스크립트 dedup 후 LLM 추가 검증)
- ❌ **log.md 의 과거 엔트리 수정·삭제** — 항상 append (예외는 §7 의 전체 재구축, 오너만)
- ⚠️ 페이지 삭제·대규모 리팩터는 사용자 확인 후
- ⚠️ schema 큰 변경도 사용자 확인 후

---

## 사용자·시스템 운영 reference

단축 명령어 / 동기화·자동화 (launchd, 여러 기기 운용) → **`.docs/operations.md`**

---

_이 schema는 살아있는 문서. 워크플로우가 명확히 진화하면 갱신하세요._
