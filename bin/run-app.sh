#!/bin/bash
# 설정 세 개를 바꿔 가며 앱을 실행하고, 어떻게 끝났는지 한 줄로 알려 준다.
# 사용법: run-app.sh MEMORY_LIMIT CPU_MAX_OCCUPY MULTI_THREAD_ENABLE 최대초 로그파일
export AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 AGENT_LOG_DIR=/var/log/agent-app
export AGENT_UPLOAD_DIR=$AGENT_HOME/upload_files AGENT_KEY_PATH=$AGENT_HOME/api_keys
export MEMORY_LIMIT="$1" CPU_MAX_OCCUPY="$2" MULTI_THREAD_ENABLE="$3"
while pgrep -f "^$AGENT_HOME/agent-app-leak" > /dev/null; do sleep 1; done   # 앞 실험이 끝나기를 기다린다
start=$(date +%s)
timeout -s KILL "$4" "$AGENT_HOME/agent-app-leak" > "$5" 2>&1
code=$?
took=$(($(date +%s) - start))
if [ "$took" -ge "$4" ]; then how="정한 시간이 다 되어 실험을 끝냄 (앱은 살아 있었음)"
elif [ "$code" -gt 128 ]; then how="SIG$(kill -l $((code - 128)))($((code - 128)))을 받고 종료"
else how="스스로 종료"; fi
echo "[결과] MEMORY_LIMIT=$1 CPU_MAX_OCCUPY=$2 MULTI_THREAD_ENABLE=$3 → ${took}초 뒤 종료 코드 $code: $how" >> "$5"
