#!/bin/bash
# 살아 있지만 멈춘 앱(교착 상태)을 찾는다. monitor.sh가 놓치는 경우를 메운다.
# 두 조건이 함께 맞을 때만 멈춤으로 본다: 로그가 한도 넘게 그대로 + 그동안 CPU를 쓰지 않음
# 사용법: freeze-check.sh [로그가 멈춘 한도(초), 기본 60]     종료 코드: 0 정상, 1 멈춤 의심, 2 확인 불가
export PATH=/usr/sbin:/usr/bin:/bin LC_ALL=C
LIMIT="${1:-60}"; PROBE=5
APP_LOG=/var/log/agent-app/agent_app.log
WARN_FILE=/var/log/agent-app/monitor-warn.log
PATTERN="^/home/agent-admin/agent-app/agent-app-leak"

pids=$(pgrep -f "$PATTERN") || { echo "[확인 불가] 앱이 없습니다. monitor.sh가 알릴 상황입니다"; exit 2; }
[ -r "$APP_LOG" ] || { echo "[확인 불가] 로그를 읽을 수 없습니다: $APP_LOG"; exit 2; }
ticks() { for p in $pids; do cat "/proc/$p/stat"; done 2>/dev/null | awk '{ s += $14 + $15 } END { print s + 0 }'; }

a=$(ticks); sleep "$PROBE"; b=$(ticks)
age=$(($(date +%s) - $(stat -c %Y "$APP_LOG")))
state="로그 멈춤 ${age}초 (한도 ${LIMIT}초), ${PROBE}초 동안 CPU $((b - a))틱"
if [ "$age" -ge "$LIMIT" ] && [ $((b - a)) -le 1 ]; then
    echo "[WARNING] freeze: $state"
    printf '[%s] [WARNING] freeze: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$state" >> "$WARN_FILE"
    exit 1
fi
echo "[OK] $state"
