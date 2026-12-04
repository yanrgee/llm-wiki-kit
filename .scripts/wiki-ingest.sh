#!/bin/bash
# LLM wiki — adaptive ingest pipeline (담당 기기 한 대에서만 돈다)
# Triggers: launchd WatchPaths(sources, intake) + StartInterval(600s).
# Flow: pull → dedup → claude (§5.1 decision-first) → archive → inbox refresh → notify → push.
set -uo pipefail

VAULT="${LLM_WIKI:-$HOME/llm-wiki}"
# 윈도우 환경변수는 D:\path 형태다. Git Bash 경로로 맞춘다.
command -v cygpath >/dev/null 2>&1 && VAULT=$(cygpath -u "$VAULT")
WIKI_NAME="$(basename "$VAULT")"   # 알림 제목
LOG="$VAULT/.state/ingest.log"
LOCK_DIR="$VAULT/.state/ingest.lock.d"
mkdir -p "$VAULT/.state"

# ============ node on PATH (launchd) ============
# node 가 nvm 안에 있으면 로그인 셸만 위치를 안다. launchd 는 로그인 셸을 안 띄우므로 PATH 에 node 가 없고,
# Claude Code 훅을 node 로 쓴 경우 "command not found" 로 조용히 죽는다(훅 실패는 막지 않는다).
# claude 본체는 네이티브 바이너리라 ingest 는 계속 돌아서 아무도 모른다.
# 「가장 새 버전」이 아니라 nvm 의 default alias 를 따른다 — 버전을 올리면 같이 따라온다.
if ! command -v node >/dev/null 2>&1; then
  _nvm_default=$(cat "$HOME/.nvm/alias/default" 2>/dev/null || true)
  # alias 파일은 `v22` 로도 `24.1.0` 으로도 적힌다(nvm alias default 에 뭘 넘겼느냐에 따라).
  # 버전 디렉토리는 항상 `v` 로 시작하므로 앞의 v 를 떼고 다시 붙여 맞춘다 — 안 그러면
  # `24.1.0*` 이 `v24.1.0` 과 안 맞아 node 를 조용히 못 찾는다(node 훅이 전부 no-op).
  [ -n "${_nvm_default:-}" ] && _nvm_default="v${_nvm_default#v}"
  if [ -n "${_nvm_default:-}" ]; then
    _node_bin=$(ls -d "$HOME"/.nvm/versions/node/"$_nvm_default"*/bin 2>/dev/null | sort -V | tail -1)
    [ -n "${_node_bin:-}" ] && export PATH="$_node_bin:$PATH"
  fi
  command -v node >/dev/null 2>&1 \
    || echo "[$(date '+%F %T')] WARN: node not found — node 로 쓴 훅은 이번 런에 돌지 않는다" >> "$LOG"
fi

# ============ helpers ============

# 데스크톱 알림. 메시지를 스크립트 문자열에 끼워 넣지 않고 인자·환경변수로 넘긴다 — 파일 이름에 따옴표가 있어도 깨지지 않는다.
# 알림이 안 뜨는 환경(리눅스, 잠긴 화면 등)에서도 흔적이 남도록 로그에 먼저 적는다.
notify() {  # notify <본문> <부제> <소리>
  echo "[$(date '+%F %T')] ALERT: $2 — $1" >> "$LOG"
  if command -v osascript >/dev/null 2>&1; then
    osascript - "$1" "$2" "$3" "$WIKI_NAME" >> "$LOG" 2>&1 <<'APPLESCRIPT' || true
on run argv
  display notification (item 1 of argv) with title (item 4 of argv) subtitle (item 2 of argv) sound name (item 3 of argv)
end run
APPLESCRIPT
  elif command -v powershell.exe >/dev/null 2>&1; then
    # 추가 모듈 없이 쓰는 윈도우 토스트. AppId 는 Windows PowerShell 의 것을 빌린다.
    MSYS_NO_PATHCONV=1 WIKI_NOTIFY_TITLE="$WIKI_NAME — $2" WIKI_NOTIFY_BODY="$1" powershell.exe -NoProfile -NonInteractive -Command '
      [void][Windows.UI.Notifications.ToastNotificationManager,Windows.UI.Notifications,ContentType=WindowsRuntime]
      $x=[Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
      $n=$x.GetElementsByTagName("text")
      [void]$n.Item(0).AppendChild($x.CreateTextNode($env:WIKI_NOTIFY_TITLE))
      [void]$n.Item(1).AppendChild($x.CreateTextNode($env:WIKI_NOTIFY_BODY))
      [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe").Show([Windows.UI.Notifications.ToastNotification]::new($x))
    ' >> "$LOG" 2>&1 || true
  fi
}

# 실제로 도는 파이썬을 찾는다. 윈도우의 python3 은 스토어로 안내하는 별칭일 수 있어 이름만 봐선 모른다.
PYTHON=""
for _py in python3 python; do
  if [ "$("$_py" -c 'print("ok")' 2>/dev/null | tr -d '\r')" = ok ]; then PYTHON="$_py"; break; fi
done

# Normalize stdin to Unicode NFC (macOS filesystem may return NFD for Korean paths).
# Keeps log.md-logged paths and find(1) output byte-comparable for dedup. Fallback: passthrough.
# ⚠️ surrogateescape 필수. 기본 strict 로 두면 log.md 나 파일명에 깨진 바이트가 **하나만** 있어도
#    UnicodeDecodeError 로 죽는데, 파이프 중간이라 **그때까지 출력한 앞부분만 남는다** — 즉 그 지점
#    이후의 소스가 전부 「미기록」이 되어 조용히 전량 재수집된다(실측: 0xff 하나에 중단).
#    surrogateescape 는 디코드 불가 바이트를 왕복 보존하므로 정규화만 건너뛰고 줄은 살아남는다.
# newline:  윈도우에서 출력 줄바꿈이 CRLF 로 바뀌면 경로 비교가 어긋난다.
if [ -n "$PYTHON" ]; then
  nfc() { "$PYTHON" -c 'import sys,unicodedata
sys.stdin.reconfigure(encoding="utf-8", errors="surrogateescape")
sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape", newline="\n")
for l in sys.stdin: sys.stdout.write(unicodedata.normalize("NFC", l))'; }
else
  nfc() { cat; }
fi

refresh_inbox() {
  local pending="" approved=""
  shopt -s nullglob
  for f in "$VAULT"/intake/*.md; do
    [ -f "$f" ] || continue
    [[ "$(basename "$f")" == "README.md" ]] && continue
    local status src proj slug
    status=$(awk -F': *' '/^status:/{print $2; exit}' "$f" | tr -d '\r')
    # `source:` 는 경로라 `-F': *'` 로 쪼개면 경로 안의 ': ' 에서 앞토막만 남는다 — dedup 쪽(§2)과
    # 같은 버그다. 여기는 표시 전용이라 실害가 작지만, 한 파일 안에 두 방식이 있으면 다음 사람이
    # 틀린 쪽을 복사한다. `status:`/`suggested_space:` 는 값이 단어라 현행 유지.
    src=$(sed -n '/^source:/{s/^source:[[:space:]]*//;p;q;}' "$f" | tr -d '\r' | sed 's/[[:space:]]*$//')
    proj=$(awk -F': *' '/^suggested_space:/{print $2; exit}' "$f")
    slug=$(basename "$f" .md)
    case "$status" in
      pending)  pending+="- [[$slug]] — src: \`$src\`, space guess: \`${proj:-?}\`"$'\n' ;;
      approved) approved+="- [[$slug]] — src: \`$src\`"$'\n' ;;
    esac
  done
  shopt -u nullglob

  cat > "$VAULT/inbox.md" <<EOF
---
title: 인박스 (Intake Inbox)
slug: inbox
---

# 인박스

자동 생성. [[CLAUDE]] §5.3 / §5.4 — hold 된 source 들의 triage 대기열.
직접 편집해도 다음 ingest 실행 시 덮어쓰여집니다 (실제 결정은 \`intake/<slug>.md\` 의 frontmatter 에서).

## Pending — 당신의 결정 대기

${pending:-_없음_}

## Approved — 다음 ingest 사이클에 자동 처리

${approved:-_없음_}
EOF
}

count_pending() {
  grep -lE '^status:[[:space:]]*pending' "$VAULT"/intake/*.md 2>/dev/null \
    | grep -v README | wc -l | tr -d ' '
}

# ============ main ============

mkdir -p "$VAULT/.state" "$VAULT/intake/.archive" "$VAULT/projects"

# single-instance lock (mkdir is atomic)
# 강제 종료·재부팅으로 남은 잠금은 이후 모든 트리거를 조용히 건너뛰게 한다. 충분히 오래된 잠금은 지우고 알린다.
# 오래 걸리는 런도 실제로 있으니, ingest 중인 claude 가 보이면 나이와 상관없이 지우지 않는다.
LOCK_STALE_MIN="${LOCK_STALE_MIN:-360}"
ingest_alive() {
  if command -v pgrep >/dev/null 2>&1; then
    pgrep -f 'LLM wiki adaptive ingest' >/dev/null 2>&1
  elif command -v powershell.exe >/dev/null 2>&1; then
    # 이 조회의 명령줄에도 같은 문구가 들어가므로 node·claude 프로세스만 본다. 조회가 실패하면 살아 있다고 본다.
    [ "$(powershell.exe -NoProfile -NonInteractive -Command '
      @(Get-CimInstance Win32_Process -Filter "Name=\"node.exe\" OR Name=\"claude.exe\"" | Where-Object { $_.CommandLine -match "LLM wiki adaptive ingest" }).Count
    ' 2>/dev/null | tr -d '\r[:space:]')" != 0 ]
  else
    return 1
  fi
}
if [ -n "$(find "$LOCK_DIR" -maxdepth 0 -mmin +"$LOCK_STALE_MIN" 2>/dev/null)" ] && ! ingest_alive; then
  rmdir "$LOCK_DIR" 2>/dev/null && notify "${LOCK_STALE_MIN}분 넘은 잠금을 지웠다 — 이전 실행이 비정상 종료된 것 같다" "남은 잠금 제거" "Basso"
fi
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  echo "[$(date '+%F %T')] another instance running, skip" >> "$LOG"
  exit 0
fi
trap 'rmdir "$LOCK_DIR" 2>/dev/null' EXIT

cd "$VAULT" || { echo "[$(date '+%F %T')] cd failed" >> "$LOG"; exit 1; }
echo "[$(date '+%F %T')] === run start ===" >> "$LOG"

# 1. sync remote
if ! git pull --rebase --autostash >> "$LOG" 2>&1; then
  echo "[$(date '+%F %T')] git pull failed, abort" >> "$LOG"
  exit 1
fi

# 1b. 담당 기기 확인 — ingest 는 한 대만 돈다 (.docs/operations.md 「담당 기기 가드」).
#     락은 기기 로컬이라 두 대가 같은 주기에 돌면 같은 소스를 둘 다 ingest 하고, 늦은 쪽은 push 실패 뒤
#     rebase 충돌로 계속 멈출 수 있다. 두 번째 맥이 설치 안내를 그대로 따르면 바로 그렇게 된다.
#     담당은 레포의 .scripts/ingest-host 에 적힌 기기 ID 가 정한다. pull 뒤에 보는 건 담당 변경을 따라가려고.
#     기기 이름(hostname)은 못 쓴다 — 맥은 기본 이름이 같아(MacBook-Pro) 두 대를 못 가른다.
#     🔴 없거나 못 읽으면 막는다(fail closed): 조용히 통과시키면 이 가드가 있는 이유가 없다.
case "$(uname -s)" in
  Darwin) MACHINE_ID=$(/usr/sbin/ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | awk -F'"' '/IOPlatformUUID/{print $4; exit}') ;;
  Linux)  MACHINE_ID=$(tr -d '[:space:]' < /etc/machine-id 2>/dev/null) ;;
  MINGW*|MSYS*) MACHINE_ID=$(MSYS_NO_PATHCONV=1 reg.exe query 'HKLM\SOFTWARE\Microsoft\Cryptography' /v MachineGuid 2>/dev/null | tr -d '\r' | awk '/MachineGuid/{print $NF; exit}') ;;
  *)      MACHINE_ID="" ;;
esac
INGEST_HOST=$(grep -v '^[[:space:]]*#' .scripts/ingest-host 2>/dev/null | tr -d '[:space:]\r')
if [ -z "${MACHINE_ID:-}" ] || [ -z "$INGEST_HOST" ] || [ "$MACHINE_ID" != "$INGEST_HOST" ]; then
  echo "[$(date '+%F %T')] 담당 기기 아님 — ingest 안 함 (이 기기 ${MACHINE_ID:-ID 못 읽음} / 담당 ${INGEST_HOST:-.scripts/ingest-host 없음})" >> "$LOG"
  # 알림은 하루 한 번 — 10분마다 울리면 끄게 되고, 꺼진 경보는 없는 경보다
  _stamp="$VAULT/.state/not-ingest-host.notified"
  if [ "$(cat "$_stamp" 2>/dev/null)" != "$(date +%F)" ]; then
    date +%F > "$_stamp"
    notify "이 기기는 ingest 담당이 아니라 건너뛰었다 — 이 기기의 ingest 스케줄을 내리거나 .scripts/ingest-host 를 확인" "ingest 담당 기기 아님" "Basso"
  fi
  exit 0
fi

# 2. compute work items
#
# ⚠️ 이 절의 sort/comm 은 전부 LC_ALL=C 다. 계약이 「바이트 단위로 같은 문자열」인데 UTF-8 로케일의
#    collation 은 서로 다른 두 문자열을 동률로 볼 수 있고, 그러면 comm 이 소스 하나를 조용히
#    NEW_SRC 에서 빼 버린다. launchd(로케일 없음)와 수동 실행(UTF-8)의 결과가 갈리는 것도 막는다.
#    ❌ 전역 export 는 금지 — 아래 격리 카드의 `tr -cs '[:alnum:]'` 슬러그 생성이 한글에서 달라진다.
ALL_SOURCES=$(find sources -type f \
  ! -name 'README.md' ! -name '.DS_Store' \
  ! -name '*.tmp' ! -name '*.crdownload' ! -name '~$*' \
  2>/dev/null | nfc | LC_ALL=C sort -u)

HELD=""
shopt -s nullglob
for f in intake/*.md; do
  [[ "$(basename "$f")" == "README.md" ]] && continue
  # frontmatter 의 `source:` 값. `awk -F': *'` 로 필드를 쪼개면 경로에 ': ' 가 들어가는 순간
  # 앞토막만 남아 아래 comm 에서 안 맞고, 그 소스는 격리돼 있어도 매번 신규로 잡힌다.
  # 접두사만 떼고 CR(윈도우 편집)·따옴표·뒤 공백을 지운다 — 하나라도 남으면 문자열 비교가 빗나간다.
  # ⚠️ 순서 주의: **공백을 먼저** 지워야 한다. 따옴표를 먼저 벗기면 `"x.md"␣` 에서 닫는 따옴표가
  #    줄 끝이 아니라 안 벗겨지고, 이어 공백만 지워져 `x.md"` 가 남는다 → HELD 미매칭 → 재수집.
  #    그리고 짝으로 벗긴다 — 한쪽만 있는 따옴표는 데이터 이상이므로 조용히 고치지 않는다.
  # `q` 로 첫 매치에서 끝낸다(`| head -1` 은 SIGPIPE 로 rc=141 을 만들어 pipefail 과 부딪힌다).
  src=$(sed -n '/^source:/{s/^source:[[:space:]]*//;p;q;}' "$f" \
        | tr -d '\r' | sed 's/[[:space:]]*$//; s/^"\(.*\)"$/\1/; s/^'\''\(.*\)'\''$/\1/')
  [ -n "${src:-}" ] && HELD+="$src"$'\n'
done
shopt -u nullglob
HELD=$(printf '%s' "$HELD" | nfc | LC_ALL=C sort -u)

# dedup 의 질문은 「이 소스가 log.md 에 기록됐나」다.
# ⚠️ 예전엔 log 줄에서 경로를 **파싱해** 꺼냈다: `sub(/[[:space:]]+\(.*$/,"")` 로 뒤 주석을 떼는
#    방식이었는데, 기준이 「첫 ' (' 부터 줄 끝까지」라 **파일명 자체에 ' (' 가 있으면 경로가
#    거기서 잘렸다**(`요약본 (수정본).md` → `요약본`). 잘린 문자열은 find 가 준 진짜 경로와
#    영영 같아지지 않아 그 소스는 매 런 「신규」로 남는다 = 무한 재수집. 같은 이유로 괄호가 아닌
#    주석(`- sources/x.md — 설명`)도 통째로 남아 안 맞았다.
# ⇒ 파싱을 버리고 **실제 파일 목록을 기준으로 조회한다**: 소스 경로가 log 줄의 접두사이고 그 뒤가
#    줄끝·공백·탭이면 기록된 것. 주석 형식과 무관해지고, 경계 검사가 `x.md` ↔ `x.md.bak` 의
#    오매칭을 막는다. 출력은 정의상 ALL_SOURCES 의 부분집합이라 아래 comm 이 같은 문자열을 본다.

# ⚠️ log.md 를 못 읽으면 **조용히 전량 재수집**된다 — LOGGED 가 비면 모든 소스가 신규가 되고,
#    20분 뒤 격리 가드가 소스 수만큼 카드를 찍는다. 빈 결과와 읽기 실패를 가른다.
#    파일이 아예 없거나 0바이트인 것은 **부트스트랩**(첫 실행)이라 정상이므로 경고만 하고 진행한다.
LOG_NFC=""
if [ -s log.md ]; then
  LOG_NFC=$(nfc < log.md 2>>"$LOG")
  if [ -z "$LOG_NFC" ]; then
    echo "[$(date '+%F %T')] HALT: log.md 가 있는데 읽어내지 못했다 — dedup 기준이 없으므로 중단(전량 재수집 방지)" >> "$LOG"
    notify "log.md 를 읽지 못해 ingest 중단 — dedup 기준 소실" "수동 확인 필요" "Basso"
    exit 1
  fi
else
  echo "[$(date '+%F %T')] WARN: log.md 없음/빈 파일 — 전 소스를 신규로 본다(부트스트랩)" >> "$LOG"
fi

# ⚠️ `NR==FNR` 2패스는 **첫 입력이 레코드 0개면 무너진다**(2번째 파일의 첫 줄이 want 로 들어가
#    log 경로가 소스로 둔갑). `printf '%s\n'` 은 변수가 비어도 개행 1개를 내므로 첫 입력이 절대
#    비지 않는다 — 이게 이 관용구가 성립하는 전제다. `printf '%s'` 로 바꾸지 말 것.
# ⚠️ 최장일치: 실제 소스 둘이 `A` 와 `A␣…` 관계면(확장자 없는 이름·공백 든 이름) 긴 쪽의 log 줄이
#    짧은 쪽까지 「기록됨」으로 만들어 **짧은 쪽이 영영 ingest 안 된다 — 무경보.** 스키마가
#    「한 줄에 소스 하나」이므로 한 줄은 최장 후보 하나만 표시한다.
# ⚠️ awk 도 LC_ALL=C 여야 한다. UTF-8 로케일의 macOS awk 는 디코드 불가 바이트를 만나면
#    `towc: multibyte conversion failure` 로 **런 전체를 중단**한다 — nfc 가 surrogateescape 로
#    살려 보낸 줄이 여기서 다시 죽으면 결국 LOGGED 가 비어 전량 재수집이다(실측으로 잡음).
#    C 로케일이면 순수 바이트 처리라 안 죽고, length/substr 이 바이트 기준이 되어 위 「바이트
#    단위 비교」 계약과도 일치한다(양쪽 입력이 같은 바이트 스트림이므로 최장일치도 그대로 성립).
LOGGED=$(LC_ALL=C awk '
  NR==FNR { if ($0 != "") want[++n] = $0; next }
  /^[[:space:]]*-[[:space:]]+sources\// {
    line = $0
    sub(/^[[:space:]]*-[[:space:]]+/, "", line)
    gsub(/\r/, "", line)
    sub(/[[:space:]]+$/, "", line)
    best = ""
    for (i = 1; i <= n; i++) {
      p = want[i]
      if (line == p \
          || substr(line, 1, length(p) + 1) == p " " \
          || substr(line, 1, length(p) + 1) == p "\t")
        if (length(p) > length(best)) best = p
    }
    if (best != "") hit[best] = 1
  }
  END { for (p in hit) print p }
' <(printf '%s\n' "$ALL_SOURCES") <(printf '%s\n' "$LOG_NFC") | LC_ALL=C sort -u)

NEW_SRC=$(LC_ALL=C comm -23 \
  <(printf '%s\n' "$ALL_SOURCES") \
  <(printf '%s\n%s\n' "$LOGGED" "$HELD" | LC_ALL=C sort -u) \
  | grep -v '^$' || true)

APPROVED=""
shopt -s nullglob
for f in intake/*.md; do
  [[ "$(basename "$f")" == "README.md" ]] && continue
  status=$(awk -F': *' '/^status:/{print $2; exit}' "$f" | tr -d '\r')
  [ "${status:-}" = "approved" ] && APPROVED+="$f"$'\n'
done
shopt -u nullglob
APPROVED=$(printf '%s' "$APPROVED" | grep -v '^$' || true)

# 한 런의 소스 수 제한. 프롬프트는 명령줄 인자로 넘어가는데 윈도우는 길이 한도가 약 32,000자이고,
# 넘으면 claude 가 아예 안 떠서 인증 문제처럼 보인다. 나머지는 다음 주기에 처리된다.
MAX_SOURCES_PER_RUN="${MAX_SOURCES_PER_RUN:-100}"
_new_n=$(printf '%s\n' "$NEW_SRC" | grep -c . || true)
if [ "$_new_n" -gt "$MAX_SOURCES_PER_RUN" ]; then
  NEW_SRC=$(printf '%s\n' "$NEW_SRC" | sed -n "1,${MAX_SOURCES_PER_RUN}p")
  echo "[$(date '+%F %T')] 신규 소스 ${_new_n}개 중 ${MAX_SOURCES_PER_RUN}개만 이번 런에 처리" >> "$LOG"
fi

PENDING_BEFORE=$(count_pending)

if [ -z "$NEW_SRC" ] && [ -z "$APPROVED" ]; then
  echo "[$(date '+%F %T')] nothing to do" >> "$LOG"
  refresh_inbox
  if [ -n "$(git status --porcelain inbox.md 2>/dev/null)" ]; then
    git add inbox.md && git commit -m "chore: refresh inbox.md" >> "$LOG" 2>&1 \
      && git push >> "$LOG" 2>&1 || true
  fi
  exit 0
fi

# 2b. 폭주 차단 — 같은 신규 소스 집합이 반복 제시되면 dedup 이 깨진 것이다.
# dedup 기준은 log.md 의 `- sources/…` 줄인데, ingest 한 LLM 이 그 줄을 안 남기면 그 소스는
# 영원히 「신규」로 남아 10분마다 무한 재수집된다. 실제로 이틀 동안 대부분의 실행이 그렇게 헛돌았다.
FP=$(printf '%s\n%s\n' "$NEW_SRC" "$APPROVED" | shasum | awk '{print $1}')
FP_FILE="$VAULT/.state/ingest.lastfp"
STUCK_FILE="$VAULT/.state/ingest.stuck"   # 「격리가 안 먹는」 에피소드 표시 — 알림 1회 제한용
HALT_FILE="$VAULT/.state/ingest.halt"     # 「claude 연속 실패」 에피소드 표시 — 알림 1회 제한용
STRIKE_MIN_SEC=1200   # 임계 회수만으로는 안 된다 — plist 가 WatchPaths+ThrottleInterval 30 도 쓰므로
                      # 3연속이 90초에 소진될 수 있다(실측: 실행 시각이 10분 격자 밖에 흩어져 있다).
                      # 「몇 번」이 아니라 「몇 분째 막혀 있나」를 재야 운영자 감각과 맞는다.
PREV_FP=""; PREV_N=0; PREV_T0=0; PREV_RC=0
if [ -f "$FP_FILE" ]; then
  # ⚠️ `awk 'NR==2{print+0}'` 로 쓰면 안 된다 — `print +0` 으로 파싱돼 파일 내용과 무관하게
  # 항상 0 을 찍고, 그러면 카운터가 영원히 1 이라 이 가드가 **한 번도 발동하지 않는다**(실측).
  PREV_FP=$(sed -n '1p' "$FP_FILE")
  PREV_N=$(sed -n '2p' "$FP_FILE");  case "$PREV_N"  in (*[!0-9]*|'') PREV_N=0 ;;  esac
  PREV_T0=$(sed -n '3p' "$FP_FILE"); case "$PREV_T0" in (*[!0-9]*|'') PREV_T0=0 ;; esac
  PREV_RC=$(sed -n '4p' "$FP_FILE"); case "$PREV_RC" in (*[!0-9]*|'') PREV_RC=0 ;; esac
fi
NOW_S=$(date +%s)
if [ -z "$FP" ]; then
  # fingerprint 를 못 구했으면 가드를 **건너뛴다.** 빈 값으로 두면 다음 런에 ""=="" 가 참이 되어
  # 소스가 매번 달라져도 임계에 걸린다 — 실패가 뒤집힌 방향으로, 그리고 조용히 난다.
  echo "[$(date '+%F %T')] WARN: fingerprint 계산 실패 — 폭주 가드 이번 런 건너뜀" >> "$LOG"
elif [ "$FP" = "$PREV_FP" ]; then
  RUN_N=$((PREV_N + 1)); T0=$PREV_T0; [ "$T0" -eq 0 ] && T0=$NOW_S
else
  RUN_N=1; T0=$NOW_S
fi
if [ -n "$FP" ]; then
  printf '%s\n%s\n%s\n%s\n' "$FP" "$RUN_N" "$T0" "$PREV_RC" > "$FP_FILE" \
    || echo "[$(date '+%F %T')] WARN: $FP_FILE 기록 실패 — 폭주 가드가 무력화된다" >> "$LOG"
fi
if [ -n "$FP" ] && [ "$RUN_N" -ge 3 ] && [ $((NOW_S - T0)) -ge "$STRIKE_MIN_SEC" ]; then
  if [ "$PREV_RC" -ne 0 ]; then
    # 원인이 dedup 이 아니다 — claude 가 연속 실패했다(usage/rate limit·토큰 만료·네트워크).
    # 여기서 log.md 를 지목하면 오진이고, 소스를 격리하면 멀쩡한 소스를 사람 손으로 보낸다.
    echo "[$(date '+%F %T')] HALT: claude 가 ${RUN_N}회 연속 비정상 종료(rc=$PREV_RC) — dedup 문제 아님. 인증·usage 확인" >> "$LOG"
    # 알림은 에피소드당 1회. HALT 는 카운터를 안 지우므로 이 분기는 사람이 개입할 때까지
    # 10분마다 다시 온다 — 매번 울리면 며칠짜리 정지에서 알림이 수백 개가 되고,
    # 사람은 그걸 무시하는 법부터 배운다. 로그엔 매번 남긴다.
    if [ ! -f "$HALT_FILE" ]; then
      : > "$HALT_FILE"
      notify "claude 연속 실패 rc=$PREV_RC — 인증·usage 확인 필요" "ingest 정지" "Basso"
    fi
    exit 1
  fi
  # claude 는 정상 종료했는데 같은 집합이 계속 신규로 잡힌다 = dedup 이 깨졌다.
  # 전역 정지는 소스 하나 때문에 무관한 작업 전부를 무기한 막는다.
  # ⇒ 문제 소스만 intake pending 카드로 격리한다. HELD 루프가 다음 런의
  # NEW_SRC 에서 빼주므로 나머지는 즉시 재개되고, inbox·알림이 사람에게 보인다.
  # ★ pending 은 「사람 대기」라는 정직한 표시다 — ingest 됐다는 허위 주장이 아니다.
  ISO=0; STUCK=0
  while IFS= read -r src; do
    [ -z "$src" ] && continue
    base=$(basename "$src" .md)
    slug=$(printf '%s' "$base" | tr -cs '[:alnum:]' '-' | sed 's/^-*//; s/-*$//' | cut -c1-60)
    [ -z "$slug" ] && slug="stuck-source-$(printf '%s' "$src" | shasum | cut -c1-8)"
    card="intake/${slug}.md"
    # 이미 카드가 있는데도 이 소스가 또 NEW_SRC 에 있다 = 격리가 안 먹고 있다(HELD 추출 실패).
    # 세어 둔다 — 아래에서 이 경우를 「격리 성공」과 다르게 처리해야 한다.
    if [ -f "$card" ]; then STUCK=$((STUCK + 1)); continue; fi
    cat > "$card" <<CARD
---
title: ${base}
slug: ${slug}
status: pending
source: ${src}
created: $(date '+%F')
---

## 왜 여기 있나 (스크립트 자동 격리)

이 소스가 **${RUN_N}회 연속** 신규로 재제시됐다. claude 는 정상 종료했으므로 dedup 이 깨진 것이다 —
\`log.md\` 에 이 소스의 \`- ${src}\` 줄이 없거나, 있어도 실제 파일 경로와 안 맞는다.

**확인할 것**: \`grep -F '${src}' log.md\` · 결과가 있으면 파일명과 바이트 단위로 대조(정규화·괄호·공백).

**해제 방법**: 원인을 고친 뒤 이 카드를 지우거나, 그냥 ingest 시키려면 \`status: approved\` 로 바꾼다.
CARD
    ISO=$((ISO + 1))
  done <<< "$NEW_SRC"
  # 🔴 격리했는데도 같은 소스가 계속 온다 = 격리 자체가 안 먹는다(HELD 추출 실패 등).
  # 이때 예전처럼 `rm -f "$FP_FILE"` 로 카운터를 리셋하면 **가드가 자기 경보를 스스로 끈다** —
  # 다음 3런은 claude 를 다시 부르고, 4런째 또 「0건 격리」를 찍고, 그게 무한 반복된다.
  # 카드는 있으니 inbox 에도 새로 뜨는 게 없어 사람에겐 조용하다. ⇒ 카운터를 **유지**해
  # 이후 런이 claude 앞에서 계속 멈추게 하고, 진단을 다르게 적는다.
  if [ "$ISO" -eq 0 ] && [ "$STUCK" -gt 0 ]; then
    echo "[$(date '+%F %T')] STUCK: 재제시 ${STUCK}건이 **이미 격리 카드가 있는데도** 신규로 잡힌다 — 격리가 안 먹는다(HELD 추출 실패 의심). 카운터 유지, claude 미호출" >> "$LOG"
    # 알림은 에피소드당 1회만 — 10분마다 울리면 사람이 가드를 꺼 버린다.
    if [ ! -f "$STUCK_FILE" ]; then
      : > "$STUCK_FILE"
      notify "격리한 소스 ${STUCK}건이 계속 재수집됨 — 격리가 안 먹는다" "수동 확인 필요" "Basso"
    fi
    exit 0
  fi
  rm -f "$STUCK_FILE"
  echo "[$(date '+%F %T')] ISOLATE: ${RUN_N}회 연속 재제시 → intake pending 카드 ${ISO}건 생성(기존 카드 ${STUCK}건), 파이프라인은 계속" >> "$LOG"
  notify "소스 ${ISO}건이 반복 재수집돼 격리됨 — inbox 확인" "dedup 파손 의심" "Basso"
  refresh_inbox
  if [ -n "$(git status --porcelain)" ]; then
    git add -A && git commit -m "wiki: 반복 재수집 소스 ${ISO}건 격리 (dedup 파손 의심)" >> "$LOG" 2>&1 && git push >> "$LOG" 2>&1 || true
  fi
  rm -f "$FP_FILE"
  exit 0
fi
# 여기까지 왔으면 정상 경로다 — 막혀 있던 상태가 풀렸으면 에피소드 표시를 지운다.
rm -f "$STUCK_FILE"

# 3a. 교훈 목록 분할 판정 (CLAUDE.md §5.2.2) — 언제 나눌지는 모델이 아니라 여기서 잰다.
#     lessons.md 는 매 ingest 마다 통째로 읽혀 「이미 있는 교훈인가」를 가르는 파일이라, 길어지면
#     중간을 대충 읽고 중복을 만든다. 한 번 나뉜 뒤(lessons/_*.md 존재)에는 다시 지시하지 않는다.
LESSON_SPLIT_AT="${LESSON_SPLIT_AT:-300}"
SPLIT_NOTE=""
if [ -f lessons.md ] && ! ls lessons/_*.md >/dev/null 2>&1; then
  LN=$(wc -l < lessons.md | tr -d ' ')
  if [ "$LN" -gt "$LESSON_SPLIT_AT" ]; then
    SPLIT_NOTE="
== 교훈 목록 분할 지시 ==
lessons.md 가 ${LN}줄로 기준(${LESSON_SPLIT_AT}줄)을 넘었다. 소스를 처리하기 **전에** CLAUDE.md §5.2.2 「나누라는 지시를 받으면」 절차대로 lessons.md 를 주제별로 나눌 것. 그다음 소스는 「나눈 뒤 대조 절차」로 처리한다.
"
    echo "[$(date '+%F %T')] SPLIT 지시: lessons.md ${LN}줄 > ${LESSON_SPLIT_AT}" >> "$LOG"
  fi
fi
# 나뉜 뒤: 주제 목록 하나가 커지면 그 주제를 둘로 (§5.2.2). 셀 것은 파일 줄이 아니라 교훈 줄.
SUBJECT_SPLIT_AT="${SUBJECT_SPLIT_AT:-150}"
BIG_SUBJECTS=""
shopt -s nullglob
for _lf in lessons/_*.md; do
  _n=$(grep -c '^- \[\[' "$_lf" || true)
  [ "${_n:-0}" -gt "$SUBJECT_SPLIT_AT" ] && BIG_SUBJECTS="${BIG_SUBJECTS}- ${_lf} (교훈 ${_n}줄)
"
done
shopt -u nullglob
if [ -n "$BIG_SUBJECTS" ]; then
  SPLIT_NOTE="${SPLIT_NOTE}
== 주제 목록 분할 지시 ==
아래 주제 목록이 기준(교훈 ${SUBJECT_SPLIT_AT}줄)을 넘었다. 소스를 처리하기 **전에** CLAUDE.md §5.2.2 「주제 목록 하나가 커지면」 절차대로 각각 둘로 나눌 것.
${BIG_SUBJECTS}"
  echo "[$(date '+%F %T')] SUBJECT SPLIT 지시: $(echo "$BIG_SUBJECTS" | grep -c .)개" >> "$LOG"
fi

# 3a'. STATUS 축약 지시 (CLAUDE.md §5.2.1 길이 상한) — 넘친 걸 재는 건 wiki-verify 한 곳이다.
#      3c 의 경고는 로그에만 남아 다음 ingest 가 못 보고, ingest 는 매 스냅샷마다 덧붙이기만 해서
#      상한을 넘은 뒤에도 계속 자랐다. 그래서 잰 결과를 이 런의 프롬프트에 넣는다. 다 줄 때까지 매 런 지시한다.
STATUS_OVER=""
[ -f .scripts/wiki-verify.py ] && STATUS_OVER=$("${PYTHON:-python3}" -I .scripts/wiki-verify.py "$VAULT" --status-over 2>>"$LOG" | sed 's/^/- /')
if [ -n "$STATUS_OVER" ]; then
  SPLIT_NOTE="${SPLIT_NOTE}
== STATUS 축약 지시 ==
아래 STATUS 가 CLAUDE.md §5.2.1 상한(본문 80줄 · 8,000자, frontmatter 제외)을 넘었다. 소스를 처리한 **뒤에**(이번 소스로 갱신했으면 갱신한 결과를) 상한 안으로 줄일 것.
- 한 항목은 두세 문장 + 상세 페이지 링크로. 섹션 4개와 정보 기준일은 유지한다.
- 지우는 사실은 그 space 의 상세 페이지에 있는지 먼저 확인하고, 없으면 상세 페이지에 옮긴 뒤 지운다 — STATUS 에만 있던 사실을 잃으면 안 된다.
- 다 줄였으면 log.md 이번 항목에 updated: 로 남긴다.
${STATUS_OVER}"
  echo "[$(date '+%F %T')] STATUS 축약 지시: $(echo "$STATUS_OVER" | grep -c .)개" >> "$LOG"
fi

# 3. invoke claude
PROMPT="LLM wiki adaptive ingest. ./CLAUDE.md 의 §5 워크플로우를 그대로 따르세요.
$SPLIT_NOTE

== 신규 sources (각각 §5.1 decision 헤더부터 시작) ==
$NEW_SRC

== Approved intake cards (§5.3 카드의 suggested_namespace·suggested_space·suggested_category 확정값으로 §5.2 full ingest) ==
$APPROVED

처리 후:
- 처리한 approved 카드의 frontmatter status 를 'ingested' 로 갱신
- 본체 페이지 위치는 ./CLAUDE.md §3 layout 따라 namespace+space 결정: projects/<name>/, topics/<name>/, notes/, 또는 synthesis/ (cross-cutting)
- log.md 에는 각 source 의 상대경로(sources/...)를 한 줄씩 반드시 명시 (다음 dedup 기준)
- §5.3 hold 인 경우 본체 미터치 — intake/<slug>.md 만
- §4.5 프로젝트 페이지 짜임과 §5.2.2 교훈 층(인용 ⟦⟧ 은 원문 그대로 · 외부 사실은 topics) 을 반드시 따를 것

마지막에 변경 파일 목록만 줄별로 출력."

echo "[$(date '+%F %T')] invoking claude ($(echo "$NEW_SRC" | grep -c .) new sources, $(echo "$APPROVED" | grep -c .) approved)" >> "$LOG"
# ⚠️ alias 는 여기서 안 먹는다 — ~/.zshrc 의 alias 는 launchd 에 없고 자식 프로세스로 상속되지도 않는다.
#    그래서 바이너리를 이름으로 직접 부르고 권한은 플래그로 준다.
# 🔴 권한을 좁히는 네 플래그 — 소스 글이 모델을 조종해도 피해가 위키 페이지 안에 머물게 한다.
#    --tools: 내장 도구만 제한한다. Bash 를 빼서 명령 실행을 막는다.
#    --strict-mcp-config: 이게 없으면 --tools 와 무관하게 연결된 MCP 도구(메일·문서 등)가 전부 열린다.
#    --permission-mode acceptEdits: 위키 밖 쓰기를 막는다. bypassPermissions 는 --add-dir 과 상관없이 위키 밖에도 쓴다.
#    --disallowedTools: acceptEdits 로도 안 막히는 곳을 막는다. 프로젝트 메모리는 위키 밖인데도 쓰기가 되고 다음 세션에 자동으로 실린다.
#      스킬은 글로벌 링크로 다른 프로젝트에서 실행되고, .omc·.obsidian·규칙 문서도 뒤의 세션이 읽거나 실행한다.
#      글로 된 지시가 ingest 를 넘어 다른 세션으로 옮겨 가는 길이므로 위키 안이어도 막는다. ingest 가 쓸 일이 없는 곳들이다.
#      규칙은 Edit(경로) 만 쓴다. Edit 규칙이 Write 까지 막고, Write(경로) 규칙은 경로 검사에 안 쓰여 실행마다 경고만 남긴다.
INGEST_DENY=()
for _tool in Edit; do
  for _path in '~/.claude/**' '~/.agents/**' './.skills/**' './.codex-skills/**' './.docs/**' './.scripts/**' './.omc/**' './.obsidian/**' './CLAUDE.md' './.gitignore' './.gitattributes'; do
    INGEST_DENY+=("$_tool($_path)")
  done
done
# 보호 파일 사본 (3b-guard 가 비교·복원에 쓴다)
# log.md 는 보호 대상이 아니라(ingest 가 덧붙여야 한다) 「앞부분이 그대로인가」만 본다 — §7·§8.
PROT_SNAP=$(mktemp -d "${TMPDIR:-/tmp}/wiki-prot.XXXXXX") || PROT_SNAP=""
if [ -n "$PROT_SNAP" ]; then
  if ! cp -p CLAUDE.md log.md "$PROT_SNAP/" || { [ -d .scripts ] && ! cp -Rp .scripts "$PROT_SNAP/"; }; then
    rm -rf "$PROT_SNAP"; PROT_SNAP=""
  fi
fi
[ -z "$PROT_SNAP" ] && echo "[$(date '+%F %T')] WARN: 보호 사본 실패 — 이번 런은 3b-guard 가 꺼진다" >> "$LOG"
claude -p "$PROMPT" \
  --add-dir "$VAULT" \
  --tools "Read,Edit,Write,Grep,Glob" \
  --strict-mcp-config \
  --permission-mode acceptEdits \
  --disallowedTools "${INGEST_DENY[@]}" \
  < /dev/null >> "$LOG" 2>&1
CLAUDE_RC=$?
# 종료코드를 상태파일 4번째 줄에 남긴다. 다음 런의 폭주 가드가 이 값으로
# 「claude 가 못 돌았다」와 「dedup 이 깨졌다」를 가른다 — 둘을 한 카운터로 합치면 오진한다.
if [ -n "${FP:-}" ] && [ -f "$FP_FILE" ]; then
  printf '%s\n%s\n%s\n%s\n' "$FP" "${RUN_N:-1}" "${T0:-$(date +%s)}" "$CLAUDE_RC" > "$FP_FILE" || true
fi
[ "$CLAUDE_RC" -ne 0 ] && echo "[$(date '+%F %T')] WARN: claude 비정상 종료 rc=$CLAUDE_RC" >> "$LOG"
# claude 가 한 번이라도 정상 종료하면 「연속 실패」 에피소드는 끝난 것 — 다음 정지 때 다시 울려야 한다.
[ "$CLAUDE_RC" -eq 0 ] && rm -f "$HALT_FILE"

# 3b-guard. ingest 모델이 스크립트·검사기·스키마를 못 고치게 되돌린다.
#     claude 는 위키 안 전체에 쓰기 권한으로 돈다 — .scripts/ 가 vault 안에 있으니, 모델이 검사기를
#     느슨하게 고치면 바로 아래 3c 가 그 고친 검사기로 돌고, 7 의 `git add -A` 가 커밋해 다음 런이
#     그걸 실행한다. CLAUDE.md 변경은 스키마 §8 상 사람 확인 대상이라 ingest 가 할 일이 아니다.
#     기준은 HEAD 가 아니라 **claude 직전 사본**이다 — HEAD 로 되돌리면 사람이 아직 커밋 안 한
#     CLAUDE.md 수정까지 지운다. 새로 생긴 파일은 지우지 않고 커밋에서 빼고 알린다.
if [ -n "${PROT_SNAP:-}" ] && [ -d "$PROT_SNAP" ]; then
  CHANGED=""
  # log.md: 옛 내용이 새 로그의 앞부분 그대로여야 한다(덧붙이기만). 아니면 되돌리지 않고 알린다 —
  # 이번 런이 덧붙인 기록까지 날리면 dedup 기준이 깨지므로, 사람이 본다.
  _old=$(wc -c < "$PROT_SNAP/log.md" | tr -d ' ')
  if ! head -c "$_old" log.md 2>/dev/null | cmp -s - "$PROT_SNAP/log.md"; then
    echo "[$(date '+%F %T')] GUARD: log.md 의 과거 내용이 바뀌었다(append-only 위반) — 되돌리지 않음, 확인 필요" >> "$LOG"
    notify "log.md 과거 내용이 바뀜 — ingest.log 확인" "append-only 위반" "Basso"
  fi
  for _p in CLAUDE.md $(cd "$PROT_SNAP" && find .scripts -type f 2>/dev/null); do
    [ -f "$PROT_SNAP/$_p" ] || continue
    if ! cmp -s "$PROT_SNAP/$_p" "$_p"; then CHANGED="$CHANGED $_p"; cp -p "$PROT_SNAP/$_p" "$_p"; fi
  done
  rm -rf "$PROT_SNAP"
  if [ -n "$CHANGED" ]; then
    echo "[$(date '+%F %T')] GUARD: ingest 가 보호 파일을 고쳐서 claude 직전 상태로 되돌림:${CHANGED}" >> "$LOG"
    notify "보호 파일 되돌림:${CHANGED}" "ingest 가 스크립트·스키마를 고침" "Basso"
  fi
fi
# 새 파일 판정은 사본이 아니라 git 기준으로, 매 런 한다 — 사본 기준이면 커밋에서 뺀 파일이
# 다음 런 사본에 섞여 「새 파일」이 아니게 되고 그 런에 커밋된다. 지우지 않고 알린다(사람이 본다).
NEW_PROTECTED=$(git ls-files --others --exclude-standard -- .scripts | tr '\n' ' ')
if [ -n "$NEW_PROTECTED" ]; then
  echo "[$(date '+%F %T')] GUARD: .scripts/ 에 추적 안 된 파일 — 커밋에서 뺌: ${NEW_PROTECTED}" >> "$LOG"
  notify ".scripts/ 추적 안 된 파일: ${NEW_PROTECTED}" "보호 폴더" "Basso"
fi

# 3c. 기계 검사 (.scripts/wiki-verify.py) — 인용 대조·교훈 목록 무결성·frontmatter·끊긴 링크.
#     고치지 않고 **알리기만** 한다: 자동으로 지우면 멀쩡한 걸 날릴 수 있다. 사람이 본다.
#     ⚠️ launchd 의 python3 에 yaml 이 없을 수 있다 — 있는 것을 찾아 쓴다. 끝내 없으면
#     frontmatter 검사를 건너뛴 사실을 크게 남긴다(조용히 건너뛰면 통과처럼 보인다).
VERIFY_PY=""
for _py in /usr/local/bin/python3 "$HOME"/.pyenv/versions/*/bin/python3 python3 python; do
  if "$_py" -I -c 'import yaml' >/dev/null 2>&1; then VERIFY_PY="$_py"; break; fi   # 실행과 같은 -I 로 확인
done
[ -z "$VERIFY_PY" ] && VERIFY_PY="${PYTHON:-python3}"
if [ -f "$VAULT/.scripts/wiki-verify.py" ]; then
  # -I(격리 모드): 스크립트 폴더(.scripts/)가 sys.path 맨 앞에 안 들어가 가짜 모듈이 import 를 가로채지 못한다
  VERIFY_OUT=$("$VERIFY_PY" -I "$VAULT/.scripts/wiki-verify.py" "$VAULT" 2>&1); VERIFY_RC=$?
  echo "$VERIFY_OUT" >> "$LOG"
  if [ "$VERIFY_RC" -ne 0 ]; then
    VERIFY_HEAD=$(echo "$VERIFY_OUT" | head -1 | sed 's/"/ /g')
    notify "${VERIFY_HEAD}" "검사 실패 — ingest.log 확인" "Basso"
  fi
else
  echo "[$(date '+%F %T')] WARN: .scripts/wiki-verify.py 없음 — 검사 건너뜀" >> "$LOG"
fi

# 3b. (의도적으로 없음) log.md 에 source 줄을 스크립트가 자동 append 하는 「dedup 기록 보증」을
# 만들었다가 폐기했다. 리뷰가 잡은 이유 — 그 자동 기록은 ⓐ hold 된 소스까지 적어 스키마
# §5.3/§8("hold 면 log 미터치")을 깨고 ⓑ 트리가 이미 더러우면 claude 가 즉시 실패한 런도
# 「성공」으로 읽어 NEW_SRC 전량을 삼키며 ⓒ 무엇보다 **경보 장치인 2b 의 카운터를 리셋할 권한**을
# 가져서, 부분 성공이 반복되면 경보가 영원히 안 울린 채 유실이 누적된다.
# ⇒ 자동 복구를 포기하고 2b 의 **격리**에 맡긴다. 조용히 삼키는 것보다 사람이 보는 게 낫다.

# 4. archive ingested cards
shopt -s nullglob
for f in intake/*.md; do
  [[ "$(basename "$f")" == "README.md" ]] && continue
  status=$(awk -F': *' '/^status:/{print $2; exit}' "$f" | tr -d '\r')
  if [ "${status:-}" = "ingested" ]; then
    mv "$f" intake/.archive/ 2>>"$LOG"
  fi
done
shopt -u nullglob

# 5. refresh inbox.md
refresh_inbox

# 6. notification on new pending
PENDING_AFTER=$(count_pending)
if [ "$PENDING_AFTER" -gt "$PENDING_BEFORE" ]; then
  DELTA=$((PENDING_AFTER - PENDING_BEFORE))
  notify "새 hold ${DELTA}개 — triage 필요. 총 pending: ${PENDING_AFTER}" "intake" "Glass"
fi

# 7. commit + push
if [ -n "$(git status --porcelain)" ]; then
  git add -A
  [ -n "${NEW_PROTECTED:-}" ] && git reset -q -- .scripts >> "$LOG" 2>&1
  C_NEW=$(echo "$NEW_SRC" | grep -c . || true)
  C_APP=$(echo "$APPROVED" | grep -c . || true)
  C_PEND_DELTA=$((PENDING_AFTER - PENDING_BEFORE))
  git commit -m "wiki: cycle (new=${C_NEW} approved=${C_APP} held+=${C_PEND_DELTA})" >> "$LOG" 2>&1
  if ! git push >> "$LOG" 2>&1; then
    echo "[$(date '+%F %T')] push failed, will retry next run" >> "$LOG"
  fi
else
  echo "[$(date '+%F %T')] no changes after run" >> "$LOG"
fi

echo "[$(date '+%F %T')] === run end ===" >> "$LOG"
