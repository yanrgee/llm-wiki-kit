#!/usr/bin/env bash
# 담당이 아닌 기기용 동기화 — ingest 는 하지 않는다.
# 흐름: pull → sources/ 에 새 파일이 있으면 그것만 commit·push. 스케줄러가 주기적으로 부른다(윈도우는 작업 스케줄러).
# 설정은 .docs/operations.md 「자동 동기화 — 윈도우 작업 스케줄러 예시」.

VAULT="${LLM_WIKI:-}"
LOGDIR="${LOCALAPPDATA:-$HOME/.local/state}/llm-wiki"
LOG="$LOGDIR/sync.log"
LOCK="$LOGDIR/sync.lock.d"
LOCK_STALE_MIN=30   # 작업 시간 제한(5분)보다 충분히 길게
mkdir -p "$LOGDIR"
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

# 숨은 창으로 도는 작업에서는 stderr 도 종료 코드도 안 보인다. 로그에 남겨야 흔적이 있다.
[ -n "$VAULT" ] || { log "LLM_WIKI 가 비어 있어 중단 — 위키 클론 경로를 설정하세요"; exit 1; }

# 시간 제한으로 강제 종료되면 trap 이 안 돌아 잠금이 남는다. 그대로 두면 이후 주기가 전부 건너뛰는데
# 스케줄러 결과는 0 이라 아무도 모른다. 그래서 오래된 잠금은 지우고 기록을 남긴다.
if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +"$LOCK_STALE_MIN" 2>/dev/null)" ]; then
  rmdir "$LOCK" 2>/dev/null && log "오래된 잠금 제거 (${LOCK_STALE_MIN}분 초과)"
fi
mkdir "$LOCK" 2>/dev/null || { log "another instance running, skip"; exit 0; }
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

cd "$VAULT" || { log "cd failed: $VAULT"; exit 1; }

git pull --rebase --autostash -q >> "$LOG" 2>&1 || { log "git pull failed, abort"; exit 1; }

# 새·바뀐 소스만 스테이징. 삭제는 올리지 않는다 (sources/ 는 불변).
# -A 를 쓰면 편집 중인 페이지까지 올라가 담당 기기의 ingest 와 같은 파일을 동시에 고치게 된다.
git add --ignore-removal -- sources/ >> "$LOG" 2>&1
# -z: 기본 출력은 한글 경로를 따옴표로 싸서 내보내 아래 판정이 「sources/ 밖」으로 오해한다.
STAGED="$(git diff --cached --name-only -z | tr '\0' '\n')"

if [ -n "$STAGED" ]; then
  OTHER="$(echo "$STAGED" | grep -v '^sources/')"
  if [ -n "$OTHER" ]; then
    log "sources/ 밖 파일이 스테이징돼 있어 중단: $(echo "$OTHER" | tr '\n' ' ')"
    exit 1
  fi
  N=$(echo "$STAGED" | grep -c .)
  git commit -q -m "wiki: source from non-ingest device — ${N} file(s)" >> "$LOG" 2>&1 \
    || { log "commit failed"; exit 1; }
  log "committed ${N} source file(s): $(echo "$STAGED" | tr '\n' ' ')"
fi

# 지난 주기에 push 가 실패해 남은 커밋도 여기서 같이 올린다
AHEAD=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)
[ "$AHEAD" -eq 0 ] && exit 0
git push -q >> "$LOG" 2>&1 || { log "push failed — 커밋 ${AHEAD}개 로컬에 남음, 다음 주기 재시도"; exit 1; }
log "pushed ${AHEAD} commit(s)"
