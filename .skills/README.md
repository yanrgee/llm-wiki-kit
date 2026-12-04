# .skills — Claude Code 스킬

- `wiki-push/` — 프로젝트 repo 에서 실행해 그 프로젝트의 지식 스냅샷을 `sources/<slug>/` 로 넣는다.
- `wiki-push-source/` — 레포와 무관한 지식(리서치·도구 조사·도메인 노트)을 `sources/` 루트로 넣는다. 목적지를 선언하지 않아 ingest 가 `topics/`·`notes/` 를 정한다.
- `wiki-ask/` — 위키를 검색해 출처를 달아 답한다. 읽기 전용이다.

## 연결 (기기마다 1회)

맥·리눅스:

```bash
WIKI="${LLM_WIKI:-$HOME/llm-wiki}"
mkdir -p ~/.claude/skills
ln -s "$WIKI/.skills/wiki-push"        ~/.claude/skills/wiki-push
ln -s "$WIKI/.skills/wiki-push-source" ~/.claude/skills/wiki-push-source
ln -s "$WIKI/.skills/wiki-ask"         ~/.claude/skills/wiki-ask
```

윈도우 — **cmd 에서**(PowerShell 이면 앞에 `cmd /c`). 관리자 권한이 필요 없는 junction 이다:

```bat
mkdir "%USERPROFILE%\.claude\skills" 2>nul
mklink /J "%USERPROFILE%\.claude\skills\wiki-push"        "<클론 위치>\.skills\wiki-push"
mklink /J "%USERPROFILE%\.claude\skills\wiki-push-source" "<클론 위치>\.skills\wiki-push-source"
mklink /J "%USERPROFILE%\.claude\skills\wiki-ask"         "<클론 위치>\.skills\wiki-ask"
```

클론 위치가 `~/llm-wiki` 가 아니면 환경변수 `LLM_WIKI` 를 설정한다. 링크라서 위키 repo 를 pull 하면 스킬도 같이 갱신된다.

## 프로젝트 목적지 선언 (선택)

프로젝트 repo 의 `CLAUDE.md` 또는 `AGENTS.md` 에 한 줄을 넣으면 `wiki-push` 가 그 slug 로 스냅샷을 넣는다. 없으면 레포 이름으로 정한다. 레포 이름과 위키 space 이름이 다르거나 루트가 git 이 아닌 워크스페이스일 때 쓴다.

```text
wiki-space: llm-wiki:projects/<slug>
```
