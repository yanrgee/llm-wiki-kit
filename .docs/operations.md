---
title: LLM wiki — Operations (여러 기기 운용·자동화)
slug: operations-detail
---

# 운영 reference

ingest 때는 보통 필요 없다. 설치·여러 기기 운용·문제 해결 때 본다.

## 사용자 단축 명령어

| 사용자 입력 | 동작 |
| --- | --- |
| `wiki ingest <경로/붙여넣기>` | §5.1 → 5.2/5.3 |
| `wiki triage [<slug>]` | intake 카드 검토 (`.docs/workflows.md` §5.4) |
| `wiki inbox` | inbox.md 출력 |
| `wiki query <질문>` | §5.5 |
| `wiki lint` | §5.6 |
| `wiki delete <slug> [archive\|hard]` | §5.7 |
| `wiki supersede <old> by <new>` | §5.7 |

## 여러 기기 운용 — 담당 한 대, 나머지는 넣고 조회만

| | 담당 기기 (한 대) | 나머지 기기 (OS 무관) |
| --- | --- | --- |
| 자동 ingest | 돈다 | 돌리지 않는다 |
| 소스 넣기 | `sources/` 에 놓으면 끝 | `sources/` 만 commit·push |
| 조회·`wiki-ask` | 된다 | pull 뒤 된다 |
| 페이지 손 편집 | 된다 | 되지만 시스템 파일은 건드리지 않는다 |

소스의 길은 하나다: 어느 기기에서 넣든 `origin/main` 에 올라가고, 담당 기기가 다음 주기(최대 10분)에 받아 ingest 한 뒤 결과를 push 한다. 담당 기기가 꺼져 있으면 소스는 레포에 쌓여 있다가 켜지면 처리된다.

### 왜 한 대만 도나

잠금(`ingest.lock.d`)은 기기 로컬이다. 두 기기가 같은 주기에 pull 하면 둘 다 같은 소스를 신규로 보고 ingest 한다. 늦게 push 하는 쪽은 `index.md`·`log.md` 충돌로 실패하고, 커밋이 로컬에 남은 채 다음 주기의 `git pull --rebase` 도 충돌해 그 기기의 ingest 가 계속 멈출 수 있다. 차례로 돌 때는 `log.md` 대조로 중복을 막지만 동시 실행은 못 막는다.

### 담당 기기 가드

스크립트는 pull 직후 이 기기의 ID 를 `.scripts/ingest-host` 와 비교한다. 다르거나, 파일이 비었거나, ID 를 못 읽으면 ingest 하지 않고 로그에 남긴 뒤 하루 한 번 알린다.

- 담당은 맥, 윈도우, 리눅스 어느 것이든 될 수 있다. 그 밖의 OS 는 ID 를 못 읽어 늘 막힌다.
- 기기 이름(hostname)은 쓰지 않는다. 맥 기본 이름은 겹치기 쉬워 두 대를 못 가른다.
- pull 뒤에 비교하므로 담당 변경을 따라간다.

### 담당 기기 옮기기

순서를 지킨다. 두 대가 동시에 담당이 되는 틈을 만들지 않기 위해서다.

1. 옛 담당 기기의 스케줄을 내린다. 맥: `launchctl bootout "gui/$(id -u)/com.example.llm-wiki-ingest"` · 윈도우(PowerShell): `Unregister-ScheduledTask llm-wiki-ingest`
2. `.scripts/ingest-host` 를 새 기기 ID 로 고쳐 커밋·푸시한다.
3. 새 기기에서 pull 하고 아래 「담당 기기 설치」를 한다.

기기를 새로 옮겨 오면(마이그레이션) 기기 ID 가 바뀌어 새 기기가 「담당 아님」으로 막히고, 켜 둔 옛 기기가 계속 담당으로 돌 수 있다. 같은 절차로 옮긴다.

## 담당 기기 설치 — 맥 launchd

> 🔴 담당이 아닌 맥에는 깔지 않는다. 가드가 ingest 는 막지만 그 전에 매 주기 `git pull --rebase --autostash` 가 돌아, 편집 중인 파일을 stash/pop 하다 충돌 표시를 남길 수 있다.

```bash
WIKI="$HOME/llm-wiki"     # 클론 위치
mkdir -p ~/Library/LaunchAgents
PLIST=~/Library/LaunchAgents/com.example.llm-wiki-ingest.plist
sed -e "s#__WIKI__#$WIKI#g" -e "s#__HOME__#$HOME#g" \
  "$WIKI/.scripts/launchd/com.example.llm-wiki-ingest.plist" > "$PLIST"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
```

launchd 는 로그인 셸을 안 띄운다. `which claude` 의 위치가 plist 의 PATH 에 없으면 그 폴더를 PATH 에 더한다.

세 트리거:
- **WatchPaths(sources/)** — 새 소스
- **WatchPaths(intake/)** — triage 결과 즉시 반영
- **StartInterval=600** — 10분 주기, 다른 기기의 push 수신

스크립트 흐름:
1. `git pull --rebase --autostash`
2. 담당 기기 확인 — 아니면 여기서 끝
3. `sources/` 중 `log.md`·`intake/` 어디에도 없는 신규 찾기, approved 카드 수집
4. 할 일이 없으면 `inbox.md` 만 갱신하고 종료
5. `claude -p` 실행 (§5.1 부터)
6. 보호 파일 복원·`wiki-verify.py` 검사
7. ingested 카드를 `intake/.archive/` 로 이동, `inbox.md` 재생성, 새 hold 가 생겼으면 알림
8. 변경이 있으면 commit·push

조작:

```bash
launchctl bootout "gui/$(id -u)/com.example.llm-wiki-ingest"                                  # 끄기
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/com.example.llm-wiki-ingest.plist   # 켜기
launchctl kickstart "gui/$(id -u)/com.example.llm-wiki-ingest"                                # 지금 한 번
tail -f ~/llm-wiki/.state/ingest.log                                                          # 로그
```

리눅스가 담당이면 cron 이나 systemd 로 10분마다 `LLM_WIKI=<클론 위치> bash <클론 위치>/.scripts/wiki-ingest.sh` 를 돌린다. 알림 없이 로그만 남는다. 이 키트는 리눅스 담당 구성을 시험하지 않았다.

## 담당 기기 설치 — 윈도우 작업 스케줄러

> 🔴 담당이 아닌 윈도우에는 이 작업을 걸지 않는다. 소스만 올리는 기기는 아래 「자동 동기화」를 쓴다.

필요한 것: [Git for Windows](https://git-scm.com/download/win)(Git Bash 포함), Claude Code 로그인, `pyyaml` 이 든 Python.

```powershell
cd D:\llm-wiki     # 클론 위치
(Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Cryptography).MachineGuid | Add-Content .scripts\ingest-host
git add .scripts/ingest-host; git commit -m "ingest: 담당 기기 지정"; git push
powershell -ExecutionPolicy Bypass -File .scripts\windows\register-ingest-task.ps1 -WikiDir D:\llm-wiki
```

등록 스크립트는 사용자 환경변수 `LLM_WIKI` 를 넣고, 10분마다 도는 `llm-wiki-ingest` 작업을 만든다. 맥과 달리 폴더 감시가 없어 소스는 다음 주기에 처리된다.

| 설정 | 값 | 이유 |
| --- | --- | --- |
| 로그온 유형 | 사용자가 로그온할 때만 (Interactive) | 저장된 Claude·git 자격 증명을 같은 사용자로 쓴다. 로그오프 중에는 돌지 않는다 |
| 시간 제한 | 없음 | 강제 종료되면 잠금이 남고 실행 중인 claude 가 고아가 될 수 있다. 대신 claude 가 멈추면 알림 없이 새 실행이 막힌다. 로그가 오래 안 늘면 작업을 끝내고 확인한다 |
| 중복 실행 | 새 인스턴스 시작 안 함 | |

> 🔴 **작업 스케줄러의 결과 코드로 성공을 판단하지 않는다.** `conhost --headless` 가 종료 코드를 삼켜서 실패해도 결과가 늘 0 이다. `.state\ingest.log` 를 본다. 알림이 필요한 일은 로그에 `ALERT:` 로도 남는다.

끄기: `Unregister-ScheduledTask llm-wiki-ingest`. 지금 한 번 실행: `Start-ScheduledTask llm-wiki-ingest`.

이 구성은 윈도우 11 + Git Bash + Python 3.13 에서 비관리자 권한으로, 원격을 로컬 bare 레포로 두고 시험했다. 그래서 아래는 설치한 기기에서 직접 한 번 확인한다. 로그는 `.state\ingest.log` 다.

| 확인할 것 | 어떻게 보나 | 안 되면 |
| --- | --- | --- |
| 작업 안에서 GitHub 로 push 되나 | 소스 하나를 넣고 다음 주기 뒤 로그에 `main -> main` 줄이 있는지, `git log origin/main -1` 이 그 실행의 `wiki: cycle` 커밋인지 본다 | `push failed, will retry next run` 이 남으면 같은 사용자로 Git Bash 를 열어 위키 폴더에서 `git push` 를 한 번 한다. 자격 증명 창이 뜨면 로그인해 Git Credential Manager 에 저장한다. 작업은 같은 사용자의 저장된 자격 증명을 쓴다 |
| Claude 로그인이 만료돼도 작업 안에서 이어지나 | 로그에 `WARN: claude 비정상 종료` 가 반복되거나 「ingest 정지」 알림(로그의 `HALT: claude 가 …회 연속 비정상 종료`)이 오는지 본다 | 같은 사용자로 터미널에서 `claude` 를 열어 로그인한다. 정지가 걸렸으면 `.state\ingest.lastfp` 와 `.state\ingest.halt` 를 지우고 `Start-ScheduledTask llm-wiki-ingest` 로 다시 돌린다 |
| 절전에서 깬 뒤 다시 도나 | 깨어나고 10분쯤 뒤 로그 끝에 새 `=== run end ===` 가 있는지 본다 | 작업은 놓친 실행을 깨어난 뒤 따라잡게 등록된다(StartWhenAvailable). 그래도 안 돌면 작업 스케줄러에서 「마지막 실행 시간」과 「마지막 실행 결과」를 보고 `Start-ScheduledTask llm-wiki-ingest` 로 돌려 로그를 본다. 로그오프 중에는 원래 돌지 않는다 |
| 알림이 팝업으로 뜨나 | 담당 기기 지정 전에 작업을 한 번 돌리면 「담당 기기 아님」 알림이 난다 | 알림 센터에만 있고 팝업이 없으면 설정 → 시스템 → 알림에서 방해 금지를 끄고 Windows PowerShell 알림을 켠다. 팝업이 없어도 같은 내용이 로그에 `ALERT:` 줄로 남는다 |

## 나머지 기기 — 소스를 넣고 조회만 한다

- ingest 스크립트를 돌리거나 스케줄에 걸지 않고, Claude 에게 ingest 를 시키지 않는다.
- 조회·편집 전에 `git pull`.
- 손으로 넣을 때: `git add sources/ && git commit -m "..." && git push`.
- 자동으로 넣을 때도 `sources/` 만 add 한다. `-A` 는 편집 중인 페이지까지 올려 담당 기기의 ingest 와 같은 파일을 동시에 고치게 만든다.
- 페이지 손 편집은 해도 되지만 ingest 가 고치는 시스템 파일(`index.md` `log.md` `lessons.md` `inbox.md`)은 건드리지 않는다.
- 이 기기에서 꼭 ingest 해야 하면 「담당 기기 옮기기」를 따른다.

### 자동 동기화 — 윈도우 작업 스케줄러 예시

`.scripts/wiki-sync.sh` 를 Git Bash 로 10분마다 돌린다. 폴더 감시가 아니라 주기 실행이다.

| 설정 | 값 | 이유 |
| --- | --- | --- |
| 프로그램 | `conhost.exe` | `--headless` 로 콘솔 창을 숨긴다 |
| 인수 | `--headless "C:\Program Files\Git\bin\bash.exe" -l "<클론 위치>/.scripts/wiki-sync.sh"` | PATH 의 `bash` 는 WSL 용 `WindowsApps\bash.exe` 일 수 있어 전체 경로를 쓴다 |
| 트리거 | 시간 트리거, 10분마다 반복 | |
| 로그온 유형 | 사용자가 로그온할 때만 (Interactive) | 저장된 git 자격 증명을 같은 사용자로 쓴다. 로그오프 중에는 돌지 않는다 |
| 놓친 실행 | 가능한 대로 시작 (StartWhenAvailable) | 꺼져 있다 켜졌을 때 따라잡는다 |
| 배터리 | 배터리에서도 실행 | |
| 중복 실행 | 새 인스턴스 시작 안 함 (IgnoreNew) | |
| 시간 제한 | 5분 | 강제 종료로 남은 잠금은 스크립트가 30분 뒤 지운다 |

환경변수 `LLM_WIKI` 에 클론 위치를 넣는다. 사용자 환경변수로 넣으면 재로그온 없이 다음 실행부터 적용된다. `sync.log` 는 `%LOCALAPPDATA%\llm-wiki\`(맥·리눅스는 `~/.local/state/llm-wiki/`)에 남는다. 오프라인이면 `git pull failed` 가 로그에 쌓일 수 있다.

> 🔴 **작업 스케줄러의 결과 코드로 성공을 판단하지 않는다.** `conhost --headless` 가 종료 코드를 삼켜서 실패해도 결과가 늘 0 이다. 정상 여부는 `sync.log` 와 `git log` 로 본다.

이 구성은 윈도우 11 + Git Bash 에서 비관리자 권한으로, 원격을 로컬 bare 레포로 두고 시험했다. 그래서 아래는 설치한 기기에서 직접 한 번 확인한다. 소스를 올릴 게 없는 주기에는 `sync.log` 에 아무것도 안 남으니, 작업이 돌았는지는 위키 폴더의 `.git\FETCH_HEAD` 수정 시각으로 본다.

| 확인할 것 | 어떻게 보나 | 안 되면 |
| --- | --- | --- |
| 작업 안에서 GitHub 로 push 되나 | 한글 이름의 소스 하나를 넣고 다음 주기 뒤 `sync.log` 에 `pushed 1 commit(s)` 가 있는지, 담당 기기에서 그 파일이 보이는지 본다 | `push failed` 가 남으면 같은 사용자로 Git Bash 를 열어 위키 폴더에서 `git push` 를 한 번 하고 Git Credential Manager 에 로그인을 저장한다. 남은 커밋은 다음 주기에 같이 올라간다 |
| 시간 제한으로 강제 종료된 뒤 다시 도나 | `another instance running, skip` 만 반복되는지 본다 | 스크립트가 30분 넘은 잠금을 지우고 `오래된 잠금 제거` 를 남긴다. 그 줄 없이 계속되면 `%LOCALAPPDATA%\llm-wiki\sync.lock.d` 를 지운다 |
| 절전에서 깬 뒤 다시 도나 | 깨어나고 10분쯤 뒤 `.git\FETCH_HEAD` 수정 시각이 바뀌었는지 본다 | 작업 스케줄러의 「마지막 실행 시간」을 보고 `Start-ScheduledTask <작업 이름>` 으로 돌려 본다. 로그오프 중에는 원래 돌지 않는다 |
| 맥에서 올린 한글 파일명이 그대로 오나 | 맥이 올린 한글 이름 소스를 pull 한 뒤 `git status` 가 깨끗한지 본다 | 같은 파일이 지워짐과 새 파일로 같이 보이면 자모가 풀린 이름(NFD)으로 커밋된 것이다. 맥 클론에서 `git config core.precomposeunicode true` 를 확인하고 그 파일을 다시 커밋한다 |

작업 트리에 편집이 남아 있으면 `sync.log` 에 autostash 줄이 주기마다 쌓인다. 로그 로테이션은 없다.

## 새 기기 설정 체크리스트 (클론 뒤 1회)

클론하면 따라오는 것: 스키마·`.docs/`·`.scripts/`·`.skills/`·`.gitattributes`. 레포 밖이라 기기마다 하는 것:

| 설정 | Windows | Linux | Mac |
| --- | --- | --- | --- |
| 스킬 연결 — 명령은 `.skills/README.md` | junction (`mklink /J`) | 심링크 | 심링크 |
| `LLM_WIKI` — 클론 위치가 `~/llm-wiki` 가 아닐 때 | 사용자 환경변수 | `~/.bashrc` 등 | `~/.zshrc` |
| `pyyaml` — 담당 기기에 없으면 frontmatter 검사가 건너뛰어지고 런마다 「검사 실패」 알림이 뜬다. 스크립트가 `-I` 로 돌아 `pip install --user` 로 넣은 건 못 찾으니 `python3 -I -c 'import yaml'`(윈도우는 `python -I -c 'import yaml'`)로 확인한다 | 담당이면 필수 | 담당이면 필수 | 담당이면 필수 |
| 자동 pull + `sources/` 만 push — 선택 (`.scripts/wiki-sync.sh`) | 작업 스케줄러 | cron/systemd로 직접 건다 | launchd 로 직접 건다 (예시 파일 없음) |
| PDF·오피스 문서 — `.gitignore` 대상이라 push 해도 **다른 기기로 안 넘어간다** | 담당 기기의 `sources/` 에 직접 넣는다 | 같음 | 같음 |
| ingest 스케줄 | 담당 기기만 | 담당 기기만 | 담당 기기만 |

## 줄바꿈 — 레포는 LF 로 고정

`.gitattributes` 의 `* text=auto eol=lf` 가 모든 기기에서 작업 트리·커밋을 LF 로 맞춘다. 담당 기기의 ingest 는 `log.md` 를 grep 해 중복을 가리므로 CRLF 가 섞이면 판정이 어긋날 수 있다. 윈도우에서 `core.autocrlf=false` 로 해결하려 하지 않는다 — `.gitattributes` 가 있으면 필요 없다.

## 트러블슈팅

### 소스를 넣었는데 ingest 가 안 돈다 — 남은 잠금

스크립트는 `mkdir .state/ingest.lock.d` 로 잠그고 종료할 때 지운다. 강제 종료나 재부팅으로 못 지우면 이후 트리거가 `another instance running, skip` 으로 끝난다. 잠금이 6시간(`LOCK_STALE_MIN`)을 넘고 ingest 중인 claude 가 안 보이면 스크립트가 지우고 알린다. 그 전에 풀려면:

```bash
tail ~/llm-wiki/.state/ingest.log        # skip 만 반복되나?
ls -la ~/llm-wiki/.state/ingest.lock.d   # 잠금이 남았나?

# 복구 — 둘 다 비어 있을 때만 지운다
pgrep -fl wiki-ingest.sh
pgrep -fl 'LLM wiki adaptive ingest'     # 스크립트가 죽어도 자식 claude 는 위키를 고치고 있을 수 있다
rmdir ~/llm-wiki/.state/ingest.lock.d
```

윈도우에서는 PowerShell 로 프로세스를 본다. 이 명령 자신을 빼고 아무것도 안 나올 때만 잠금 폴더를 지운다:

```powershell
Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'wiki-ingest\.sh|LLM wiki adaptive ingest' } | Select-Object ProcessId, Name
Remove-Item .state\ingest.lock.d
```

### 다른 기기에서 넣은 소스가 안 올라간다

그 기기의 `sync.log` 를 본다. 작업 스케줄러 결과는 실패해도 0 이라 근거가 안 된다.
- 로그 파일이 없다: 작업이 실행되지 않았거나 로그 폴더가 다른 곳에 있다.
- `LLM_WIKI 가 비어 있어 중단`: 환경변수를 설정한다.
- `sources/ 밖 파일이 스테이징돼 있어 중단`: 사람이 풀 때까지 주기마다 반복되고 그동안 소스도 안 올라간다. 로그에 적힌 파일을 `git restore --staged <파일>` 로 내린다.
- `another instance running, skip` 만 반복: 잠금은 30분이 지나면 스크립트가 지운다.

### 「담당 기기 아님」 알림이 뜬다

이 기기 ID 와 `.scripts/ingest-host` 가 다르다는 뜻이다. 이 기기가 담당이 아니면 스케줄을 내리고, 담당이어야 하면 「담당 기기 옮기기」를 따른다.

### 소스가 많은데 일부만 처리된다

한 런은 소스 100개(`MAX_SOURCES_PER_RUN`)까지만 처리하고 나머지는 다음 주기로 넘긴다. 윈도우 명령줄 길이 한도를 넘지 않기 위해서다.

### 같은 소스가 계속 처리되거나 카드가 생긴다

중복 판정은 `log.md` 의 `- sources/<경로>` 줄로 한다. 그 줄이 없으면 같은 소스가 반복 제시되고, 스크립트가 20분 넘게 3회 반복된 소스를 `intake/` 카드로 격리한다. 카드 안내대로 `log.md` 와 파일명을 바이트 단위로 대조한다.

## 알림

새 hold, 검사 실패, ingest 정지, 보호 파일 복원이 생기면 데스크톱 알림을 띄운다. 윈도우에서 팝업이 안 뜨면 「담당 기기 설치 — 윈도우 작업 스케줄러」의 확인 표를 본다. 어느 OS 든 로그에 `ALERT:` 줄로 남으니 그쪽을 기준으로 본다. `inbox.md` 에서 pending·approved 를 한눈에 본다.
