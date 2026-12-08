# llm-wiki-kit

Claude Code로 운영하는 개인 LLM 위키의 틀입니다. 원본을 폴더에 넣으면 에이전트가 페이지로 정리하고 교차 참조를 이어 지식을 쌓습니다. [Andrej Karpathy의 LLM Wiki 모델](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f)을 실제로 몇 달 운영하며 다듬은 규칙, 스크립트, 스킬을 담았고, 위키 내용은 빠져 있습니다.

> A reference kit for running a personal LLM wiki with Claude Code: schema, single-machine auto-ingest, multi-machine operation, and skills. Docs are in Korean.

**제품이 아니라 레퍼런스입니다.** 그대로 받아 시작하셔도 되고, 필요한 부분만 가져가셔도 됩니다. 자동 ingest는 맥 launchd로 실제 운영했고, 윈도우 작업 스케줄러는 시험을 거쳤지만 장기 운영은 하지 않았습니다. 환경별 확인 범위는 `.docs/operations.md`에 적어 두었습니다.

## 먼저 알아 두실 점

- **위키 내용은 비공개 레포에 두세요.** 이 레포를 fork하지 말고 새 비공개 레포로 옮기세요. 공개 레포의 fork는 비공개로 바꿀 수 없습니다.
- **믿을 수 없는 문서는 넣지 마세요.** 자동 ingest는 사람의 확인 없이 돌아가고, 소스 안의 글이 에이전트를 조종할 수 있습니다. 스크립트는 도구를 Read·Edit·Write·Grep·Glob으로 좁히고(`--tools`), MCP를 끄고(`--strict-mcp-config`), 위키 밖 쓰기를 막으며(`--permission-mode acceptEdits`), 프로젝트 메모리와 스킬·규칙 폴더의 쓰기도 막습니다(`--disallowedTools`). 끝난 뒤에는 `CLAUDE.md`와 `.scripts/`의 변경을 되돌립니다. 그래도 위키 페이지는 조작될 수 있고, 그 결과는 자동으로 push됩니다. 플래그를 넓히면 이 보호도 사라집니다. 특히 `--strict-mcp-config`를 빼면 연결된 메일·문서 도구가 열립니다.
- **사용량이 듭니다.** 새 소스나 승인된 카드가 있을 때만 `claude -p`가 실행되며, 사용량은 본인의 Claude 계정에서 차감됩니다.
- **소스에 비밀값을 넣지 마세요.** 소스와 페이지는 git으로 다른 기기에 복제됩니다.

## 동작 방식

```mermaid
flowchart LR
  subgraph others["나머지 기기"]
    A["wiki-push · 파일 넣기"]
  end
  subgraph host["담당 기기 한 대"]
    C["launchd · 작업 스케줄러"] --> D["wiki-ingest.sh"]
    D --> E["claude -p"]
    E --> F["페이지 · index · log · 교훈"]
    E --> G["애매하면 intake 카드"]
    F --> H["wiki-verify.py"]
  end
  A -->|"sources/ 만 push"| R[("비공개 Git 원격")]
  R -->|pull| D
  H -->|"commit · push"| R
  R -->|pull| Q["wiki-ask · Obsidian 으로 조회"]
```

| 층 | 위치 | 작성 주체 |
| --- | --- | --- |
| 원본 (불변) | `sources/` | 사람, `wiki-push` |
| 보류 카드 | `intake/` | ingest (승인은 사람) |
| 페이지 | `projects/` `topics/` `notes/` `lessons/` `synthesis/` | ingest |
| 규칙 | `CLAUDE.md` `.docs/` | 사람 |
| 자동화 | `.scripts/` | 사람 |
| 스킬 | `.skills/` `.codex-skills/` | 사람 |

## 시작하기

필요한 것: 담당 기기(맥 또는 윈도우) 한 대, [Claude Code](https://claude.com/claude-code) 로그인, git, python3와 `pyyaml`, `wiki-ask`용 ripgrep(`rg`). Obsidian은 선택 사항입니다.

**위키 폴더 위치를 먼저 정하세요.** 기본값은 맥 `~/llm-wiki`, 윈도우는 예시로 `D:\llm-wiki`를 씁니다. 다른 곳에 두려면 아래 명령의 경로를 **모두** 같은 값으로 바꾸고, 환경변수 `LLM_WIKI`에 그 경로를 넣으세요. 스크립트와 스킬은 `LLM_WIKI`가 없으면 `~/llm-wiki`를 찾습니다. 경로가 한 곳이라도 어긋나면 ingest가 없는 폴더를 보거나 스킬이 위키를 못 찾습니다.

| 어디 | 맥 | 윈도우 |
| --- | --- | --- |
| 받는 위치 | 1단계 `WIKI=` 한 줄 | 1단계 `git clone`·`cd` |
| 자동 ingest 등록 | 3단계는 `$WIKI`를 그대로 씁니다 | 3단계 `-WikiDir` |
| `LLM_WIKI` (기본 위치가 아닐 때) | `~/.zshrc`에 `export LLM_WIKI=...` | 3단계 등록 스크립트가 사용자 환경변수로 넣습니다 |

### 맥

```bash
# 1. 받아서 본인의 비공개 레포로 옮깁니다
WIKI="$HOME/llm-wiki"     # 다른 위치에 두려면 여기만 바꾸고, 그 경로를 LLM_WIKI 로도 설정합니다
git clone https://github.com/yanrgee/llm-wiki-kit "$WIKI"
cd "$WIKI"
git remote set-url origin <본인의 비공개 레포 주소>
git push -u origin main

# 2. 이 기기를 담당으로 지정합니다 — 지정 전에는 ingest가 막혀 있습니다
ioreg -rd1 -c IOPlatformExpertDevice | awk -F'"' '/IOPlatformUUID/{print $4}' >> .scripts/ingest-host
git add .scripts/ingest-host && git commit -m "ingest: 담당 기기 지정" && git push

# 3. 자동 ingest를 켭니다
mkdir -p ~/Library/LaunchAgents
PLIST=~/Library/LaunchAgents/com.example.llm-wiki-ingest.plist
sed -e "s#__WIKI__#$WIKI#g" -e "s#__HOME__#$HOME#g" \
  .scripts/launchd/com.example.llm-wiki-ingest.plist > "$PLIST"
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# 4. 소스를 하나 넣고 로그를 확인합니다
cp ~/어떤-문서.md sources/
tail -F .state/ingest.log
```

### 윈도우

[Git for Windows](https://git-scm.com/download/win)가 필요합니다. PowerShell에서 실행하세요. 맥과 달리 폴더 감시 없이 10분마다 확인합니다.

```powershell
# 1. 받아서 본인의 비공개 레포로 옮깁니다
# D:\llm-wiki 는 예시입니다. 원하는 위치로 바꾸세요.
git clone https://github.com/yanrgee/llm-wiki-kit D:\llm-wiki
cd D:\llm-wiki
git remote set-url origin <본인의 비공개 레포 주소>
git push -u origin main

# 2. 이 기기를 담당으로 지정합니다 — 지정 전에는 ingest가 막혀 있습니다
(Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Cryptography).MachineGuid | Add-Content .scripts\ingest-host
git add .scripts/ingest-host; git commit -m "ingest: 담당 기기 지정"; git push

# 3. 자동 ingest를 켭니다 — -WikiDir 는 1단계와 같은 경로여야 합니다
powershell -ExecutionPolicy Bypass -File .scripts\windows\register-ingest-task.ps1 -WikiDir D:\llm-wiki

# 4. 소스를 하나 넣고 로그를 확인합니다
Copy-Item ~\어떤-문서.md sources\
# 첫 실행은 등록 1분 뒤입니다. 로그가 생길 때까지 기다립니다.
while (-not (Test-Path .state\ingest.log)) { Start-Sleep 5 }
Get-Content .state\ingest.log -Wait -Encoding UTF8
```

작업 스케줄러 결과는 실패해도 0으로 표시됩니다. 정상 여부는 `.state\ingest.log`로 확인하세요.

**첫 소스는 페이지가 아니라 `intake/` 카드로 멈출 수 있습니다.** 새 분야는 분류를 사람이 정하도록 규칙이 막아 두었기 때문이며, 실패가 아닙니다. 카드의 `status: pending`을 `status: approved`로 바꾸면 다음 주기에 페이지가 됩니다.

스킬 연결 방법은 [`.skills/README.md`](.skills/README.md)(Codex는 [`.codex-skills/README.md`](.codex-skills/README.md))에 있습니다.

## 여러 기기로 쓸 때

**ingest는 담당 기기 한 대에서만 돌리고, 나머지 기기는 소스를 넣고 조회만 합니다.** 잠금이 기기마다 따로라서 두 대가 함께 돌면 같은 소스를 중복 처리하고 push가 충돌해 멈출 수 있습니다. 그래서 스크립트가 기기 ID(`.scripts/ingest-host`)로 이를 강제합니다. 맥과 윈도우 중 어느 쪽이든 담당이 될 수 있습니다.

| | 담당 기기 (한 대) | 나머지 기기 |
| --- | --- | --- |
| 돌리는 스크립트 | `.scripts/wiki-ingest.sh` | `.scripts/wiki-sync.sh` (선택 — 손으로 `git push` 해도 됩니다) |
| 하는 일 | pull → ingest → 결과 push | 이 기기에 넣은 소스 push + pull |
| 언제 도나 (맥) | `sources/`·`intake/`가 바뀌면 바로(최소 30초 간격) + 10분마다 | 직접 등록한 주기 (launchd 예시 파일 없음) |
| 언제 도나 (윈도우) | 10분마다 (폴더 감시 없음) | 10분마다 (작업 스케줄러 예시) |

- **바로 도는 것**은 그 기기 폴더에 직접 넣은 소스입니다. 다른 기기에서 넣은 소스는 git으로 넘어오므로 담당 기기의 **다음 10분 주기**에 처리됩니다.
- 실행 시점은 OS 설정이 정합니다. 맥은 launchd plist의 `WatchPaths`·`StartInterval`(600초), 윈도우는 작업 스케줄러 등록 스크립트의 `-Minutes 10`입니다. 바꾸려면 그 값을 고치고 다시 등록합니다.
- **담당이 아닌 기기에는 `wiki-ingest.sh` 스케줄을 깔지 마세요.** 담당 확인보다 pull이 먼저 돌아, 편집 중인 파일을 stash/pop 하다 충돌을 남길 수 있습니다. 나머지 기기는 `wiki-sync.sh`만 등록하거나 손으로 push 합니다.
- **PDF·오피스 문서는 다른 기기로 넘어가지 않습니다.** `.gitignore` 대상이라, 담당 기기의 `sources/`에 직접 넣어야 합니다.

담당 기기를 옮기는 방법, 나머지 기기의 자동 동기화 등록, 새 기기 체크리스트, 문제 해결 방법은 [`.docs/operations.md`](.docs/operations.md)에 있습니다.

## 스킬

| 스킬 | 사용 위치 | 하는 일 |
| --- | --- | --- |
| `wiki-push` | 프로젝트 레포 | 그 프로젝트의 지식 스냅샷을 소스로 넣고 멈춥니다 |
| `wiki-push-source` | 어디서나 | 레포와 무관한 지식을 소스로 넣고 멈춥니다. 분류는 위키가 합니다 |
| `wiki-ask` | 어디서나 | 위키를 검색해 출처와 함께 답합니다. 읽기 전용입니다 |

넣는 스킬은 파일 하나만 올리고 페이지는 건드리지 않습니다. 판단은 ingest 한 곳에 모았습니다.

## 운영하며 정한 원칙

- **위키는 현재 상태를 말하지 않습니다.** 갱신이 수동인 지식을 세션 시작 때 자동으로 읽히면 낡은 내용이 최신처럼 공급됩니다. 현재 상태는 레포와 핸드오프 문서에 두고, 위키는 필요할 때 묻습니다.
- **중복 판정 기준은 `log.md`입니다.** 페이지가 있어도 로그 줄이 없으면 다시 수집됩니다. 그래서 로그 형식을 스키마로 강제하고, 반복해서 제시되는 소스는 격리합니다.
- **교훈은 실패 기록에서만 만듭니다.** 좋은 설계를 골랐다는 기록은 교훈이 아닙니다. 인용은 원문 그대로여야 하며 스크립트가 대조합니다.
- **판정은 모델이 아니라 스크립트가 잽니다.** STATUS 길이 초과나 교훈 목록 분할은 스크립트가 재서 프롬프트로 지시합니다. 경고가 로그에만 있으면 다음 ingest가 보지 못합니다.
- **검사는 알리기만 하고 고치지 않습니다.** 자동으로 고치면 멀쩡한 내용을 날릴 수 있고, 경보까지 스스로 꺼 버릴 수 있습니다.
- **확인이 안 되면 진행하지 않습니다.** 담당 기기인지 확인되지 않으면 ingest하지 않고, `log.md`를 읽지 못하면 중단합니다. 그대로 진행하면 두 기기가 동시에 ingest하거나, 이미 처리한 소스를 전부 다시 처리할 수 있습니다.

규칙 전문은 [`CLAUDE.md`](CLAUDE.md)에 있습니다. ingest 때마다 에이전트가 읽는 파일이니, 본인의 위키에 맞게 고쳐 쓰시면 됩니다.

## OKF와의 관계

구글 클라우드의 [Open Knowledge Format(OKF)](https://github.com/GoogleCloudPlatform/knowledge-catalog/blob/main/okf/SPEC.md)도 같은 LLM 위키 방식을 다른 도구에서 읽을 수 있는 형식으로 정리한 규격입니다. 마크다운과 YAML frontmatter, `index.md`, `log.md`, git이라는 뼈대는 같지만 이 키트는 OKF 규격을 따르지 않습니다.

- **링크:** Obsidian에서 바로 쓰려고 `[[slug]]` 링크를 씁니다. OKF는 경로를 쓰는 일반 마크다운 링크만 링크로 읽습니다.
- **필드:** OKF의 필수 필드인 `type` 대신 `category`를 씁니다. `sources`는 키 이름만 같고 값의 모양이 다릅니다.
- **목록과 로그:** `index.md`와 `log.md`의 모양이 다르고, 로그는 오래된 항목이 위에 옵니다. 중복 판정이 이 로그에 기대고 있습니다.

slug가 위키 안에서 하나뿐이라, OKF 도구에 넣어야 할 때는 위 차이를 기계적으로 바꾸는 변환 스크립트로 사본을 만들 수 있습니다. 키트에는 그 스크립트가 들어 있지 않습니다. OKF가 아직 0.x 판이어서 규격이 바뀔 수 있기 때문입니다.

## 라이선스

[MIT](LICENSE)
