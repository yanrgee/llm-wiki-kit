---
title: LLM wiki — Workflows (detail)
slug: workflows-detail
---

# Workflow 상세 (on-demand)

CLAUDE.md (CORE) 의 워크플로우 섹션 디테일 보충. LLM 이 triage / query / lint / delete-mode 결정 시 Read 로 로드. CORE 와 모순되는 규칙은 두지 않음.

---

## §5.4 Triage 상세

intake 카드를 처리하는 사용자 워크플로우:

1. `inbox.md` 에서 pending 카드 확인 (또는 Obsidian 의 `intake/` 폴더 직접 열기)
2. 카드 본문 검토 — 요약·추측 근거·ambiguities 섹션
3. frontmatter 수정:
   - `status: approved` + `suggested_namespace` / `suggested_space` / `suggested_category` 확정
   - 또는 `status: rejected` (사유는 카드 본문에 메모 권장)
4. 저장 → 다음 사이클이 §5.2 처리 (맥은 폴더 감시로 바로, 윈도우는 10분 주기 안에) → 카드는 `intake/.archive/` 로 자동 이동

### 대화로 빠른 처리

`wiki triage [<slug>]` → Claude 가 카드 펼쳐 보여주고 ambiguity 한 항목씩 사용자에게 질문 → 답변 받아 카드 갱신.

### Stale intake

`status: pending` 14일 초과 카드는 lint 가 검출. 사용자가:
- 처리 (approved/rejected) 하거나
- 카드 자체 hard delete (해당 source 는 다시 dedup 대상에 들어감)

---

## §5.5 Query 상세

1. 키워드·태그·namespace·space 로 관련 페이지 탐색 (Read·Grep·Glob)
2. 답변 안에 `[[page-slug]]` 인용 — namespace 다른 페이지도 slug 가 unique 하면 그대로 OK
3. 재사용 가치 있다고 판단되면 synthesis 페이지로 저장 제안:
   - 단일 namespace 내 → 그 namespace 의 synthesis 카테고리
   - 가로지르는 → `synthesis/` (namespace `_cross`)
4. 페이지 생성 시 `index.md` + `log.md` 갱신 (§5.2 와 같은 후처리)

답변만 하고 페이지 생성은 안 해도 됨 (모든 질의가 wiki 화 가치는 아님).

---

## §5.6 Lint 상세

### 점검 항목

| 항목                | 검출                                                                |
| ------------------- | ------------------------------------------------------------------- |
| Orphan              | 들어오는·나가는 wikilink 0개                                         |
| Stale               | `updated:` 90일 초과                                                 |
| Broken link         | `[[<slug>]]` 가 가리키는 슬러그 부재                                 |
| Oversized           | 800줄 초과 (분할 권고)                                               |
| Missing frontmatter | 필수 필드 누락 (특히 namespace, space)                               |
| Misplaced           | frontmatter `namespace/space` 와 실제 폴더 위치 불일치                |
| Stale intake        | `status: pending` 14일 초과                                          |
| Contradiction       | 같은 주제 모순 주장 (LLM 판단)                                        |
| Index drift         | `index.md` ↔ 실제 페이지 목록 불일치                                  |
| 0-byte / placeholder| 빈 .md 파일 (Obsidian 가 만든 stray placeholder 가능성, 즉시 제거)     |

### 출력

`log.md` append:
```
## YYYY-MM-DD lint | <한 줄 요약>
- orphan: N개, stale: N개, broken: N개, oversized: N개, ...
- 상세는 chat 출력 참고
```

수정은 사용자 승인 후 진행. **자동 일괄 수정 금지** (특히 페이지 삭제·이름 변경).

---

## §5.7 Delete / Supersede — 모드 상세

원자성 안전 룰 (4단계 한 패스) 은 CORE (CLAUDE.md §5.7) 참조. 여기는 모드별 상세.

### supersede (진짜 지식이 갱신될 때, 권장)
- 새 페이지 생성, 옛 페이지 frontmatter 에 `superseded_by: [[new-slug]]` 추가
- 옛 페이지 그대로 (역사 보존, 그래프에서도 노출)
- log.md: `## YYYY-MM-DD supersede | <old> → <new>`
- index.md: 옛 페이지 항목에 "(superseded by [[new]])" 표시 또는 제거 (사용자 결정)

### archive (기본 권장 — 잘못 만든 / 일단 빼고 보고 싶을 때)
- 파일을 `.deleted/<slug>.md` 로 이동
- dot-prefix 라 Obsidian 무시. git 추적 유지.
- log.md: `## YYYY-MM-DD archive | <slug>`
- index.md: 해당 항목 제거
- 복구: `.deleted/` 에서 원래 위치로 이동

### hard (완전 잘못된 것·테스트·민감 정보)
- `git rm` — git history 에만 남음
- log.md: `## YYYY-MM-DD delete | <slug>`
- index.md: 해당 항목 제거

### 어느 모드든 사후
- `[[<slug>]]` 참조가 다른 페이지에 있으면 lint 가 broken-link 로 검출
- 사용자 결정: redirect / 인용 제거 / 그대로

### 수동 삭제도 가능
Obsidian/Finder 에서 파일 직접 삭제 OK. 단:
- log.md 자동 append 안 됨 → 사후 `wiki lint` 1회로 정합성 회복
- `git add . && commit && push` 직접

원자성 규칙 (CORE §5.7) 은 모든 경우에 동일 적용 — 4단계 다 끝나기 전 Obsidian 으로 돌아가지 말 것.
