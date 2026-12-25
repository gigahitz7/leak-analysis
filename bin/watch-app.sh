#!/bin/bash
# 앱 프로세스만 골라 메모리(RSS), CPU, 스레드 수를 일정 간격으로 잰다.
# 사용법: watch-app.sh 간격초 횟수        CPU는 코어 하나를 100%로 본 값이다
export LC_ALL=C
PATTERN="^/home/agent-admin/agent-app/agent-app-leak"
HZ=$(getconf CLK_TCK)
ticks() { cat $(pgrep -f "$PATTERN" | sed 's#.*#/proc/&/stat#') 2>/dev/null | awk '{ s += $14 + $15 } END { print s + 0 }'; }
printf '%-8s %-13s %9s %7s %4s\n' TIME PIDS RSS_MB CPU% THR
a=$(ticks); ta=$(date +%s%N)
for _ in $(seq "$2"); do
    sleep "$1"
    pids=$(pgrep -f "$PATTERN" | paste -sd,)
    [ -z "$pids" ] && { echo "$(date +%T) 프로세스 없음"; exit; }
    b=$(ticks); tb=$(date +%s%N)
    ps -o rss=,nlwp= -p "$pids" | awk -v now="$(date +%T)" -v p="$pids" -v d=$((b - a)) -v ns=$((tb - ta)) -v hz="$HZ" \
        '{ r += $1; n += $2 } END { printf "%-8s %-13s %9.1f %7.1f %4d\n", now, p, r / 1024, 100 * d / hz / (ns / 1e9), n }'
    a=$b; ta=$tb
done
