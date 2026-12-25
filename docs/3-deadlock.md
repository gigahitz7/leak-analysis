# [장애] 멀티스레드를 켜면 앱이 살아 있는 채로 멈춤 (교착 상태)

| 항목 | 내용 |
|---|---|
| 라벨 | `bug` `deadlock` `priority: critical` |
| 담당 | 앱 개발팀(근본 해결), 운영(임시 조치) |
| 상태 | 임시 조치로 해소, 근본 해결 대기 |
| 심각도 | 높음. 죽지 않아서 **관제에 걸리지 않음** |
| 재현율 | 2번 중 2번 |
| 환경 | Ubuntu 24.04, x86_64, 앱 실행 계정 `agent-admin` |
| 조건 | `MULTI_THREAD_ENABLE=true` (메모리 512, CPU 20으로 다른 장애는 배제) |

## 1. Description

실행하고 10초쯤 뒤부터 로그가 더 늘지 않습니다. 프로세스도 있고 포트도 열려 있지만 아무 일도 하지 않습니다. 오류도 종료도 없습니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 20 true 60 $R/dead-1.log 2> /dev/null &); sleep 1
learner$ sudo -u agent-admin $B/watch-app.sh 5 7
TIME     PIDS             RSS_MB    CPU%  THR
18:03:17 323,324            23.1     0.0    2
18:03:22 323,324            23.2     0.2    4
18:03:27 323,324            23.2     0.0    4
18:03:32 323,324            23.2     0.0    4
18:03:37 323,324            23.2     0.0    4
18:03:42 323,324            23.2     0.0    4
18:03:47 323,324            23.2     0.0    4
```

메모리와 CPU가 한 값에 붙어 움직이지 않습니다. 정상일 때는 메모리가 3초마다 늘었습니다([1번 리포트](1-oom.md)).

## 2. Evidence & Logs

**프로세스와 포트는 살아 있고, 로그는 멈춰 있음**

```text
learner$ P=$(pgrep -n -f "^/home/agent-admin/agent-app/agent-app-leak"); echo "$P"
324
learner$ date +%T; tail -n 1 $R/dead-1.log
18:03:47
2026-12-25 18:03:20,057 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
learner$ ss -tlnH | grep 15034
LISTEN 0      1      0.0.0.0:15034 0.0.0.0:*
```

**스레드별 상태** (`ps -L`, `top -H`)

```text
learner$ sudo ps -L -o pid,lwp,nlwp,stat,pcpu,time,wchan:12,comm -p $P
    PID     LWP NLWP STAT %CPU     TIME WCHAN        COMMAND
    324     324    3 SNl   0.1 00:00:00 futex_wait   agent-app-leak
    324     352    3 SNl   0.0 00:00:00 futex_wait   agent-app-leak
    324     353    3 SNl   0.0 00:00:00 futex_wait   agent-app-leak
learner$ top -H -b -n 1 -p $P | tail -n 4
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
    324 agent-a+  30  10  174604  21572  11772 S   0.0   0.3   0:00.05 agent-a+
    352 agent-a+  30  10  174604  21572  11772 S   0.0   0.3   0:00.00 agent-a+
    353 agent-a+  30  10  174604  21572  11772 S   0.0   0.3   0:00.00 agent-a+
learner$ sleep 5; sudo ps -L -o lwp,time,wchan:12 -p $P
    LWP     TIME WCHAN
    324 00:00:00 futex_wait
    352 00:00:00 futex_wait
    353 00:00:00 futex_wait
```

세 스레드가 모두 `S`(잠듦)이고, 커널의 `futex_wait`에서 기다립니다. `futex`는 스레드가 잠금을 기다릴 때 쓰는 기능입니다. 5초 뒤에도 CPU 시간(`TIME`)이 그대로입니다. **바빠서 느린 것이 아니라 기다리느라 멈춘 것**입니다.

**스레드 덤프.** 스레드마다 지금 커널의 어디에 멈춰 있는지(스택)와, 어떤 주소의 잠금을 기다리는지(`syscall`)를 뽑았습니다. 실행 파일을 분해하지 않고 커널이 알려 주는 정보만 읽습니다.

```text
learner$ for t in $(ls /proc/$P/task); do echo "== LWP $t"; sudo cat /proc/$P/task/$t/stack; sudo awk '{print "syscall", $1, "address", $2}' /proc/$P/task/$t/syscall; done
== LWP 324
[<0>] __futex_wait+0xc6/0x190
[<0>] futex_wait+0xb3/0x160
[<0>] do_futex+0x51/0x240
[<0>] __x64_sys_futex+0x62/0x220
[<0>] do_syscall_64+0x71/0x270
[<0>] entry_SYSCALL_64_after_hwframe+0x76/0x7e
syscall 202 address 0x7fdacc000b70
== LWP 352
[<0>] __futex_wait+0xc6/0x190
[<0>] futex_wait+0xb3/0x160
[<0>] do_futex+0x51/0x240
[<0>] __x64_sys_futex+0x62/0x220
[<0>] do_syscall_64+0x71/0x270
[<0>] entry_SYSCALL_64_after_hwframe+0x76/0x7e
syscall 202 address 0x2f412eb0
== LWP 353
[<0>] __futex_wait+0xc6/0x190
[<0>] futex_wait+0xb3/0x160
[<0>] do_futex+0x51/0x240
[<0>] __x64_sys_futex+0x62/0x220
[<0>] do_syscall_64+0x71/0x270
[<0>] entry_SYSCALL_64_after_hwframe+0x76/0x7e
syscall 202 address 0x2f412e80
```

- 시스템 호출 번호 202가 `futex`입니다. 세 스레드 모두 여기서 멈춰 있습니다.
- **주소가 서로 다릅니다.** 같은 잠금 하나를 놓고 줄을 선 것이 아니라 **각자 다른 잠금**을 기다린다는 뜻입니다. 아래 로그의 `Socket_Pool_B`, `Shared_Memory_A`와 맞습니다.
- 나머지 하나는 본 스레드로, 두 작업 스레드가 끝나기를 기다립니다.

커널은 "누가 그 잠금을 쥐고 있는지"까지는 알려 주지 않습니다. 쥔 쪽은 다음 로그의 `LOCK ACQUIRED`로 확인했습니다.

**앱의 마지막 로그**

```text
learner$ grep -E 'AgentWorker|Worker-Thread' $R/dead-1.log
2026-12-25 18:03:13,053 [WARNING] [AgentWorker] Initializing concurrent transaction processors...
2026-12-25 18:03:18,054 [INFO] [Worker-Thread-1] Process Started. Attempting to lock [Shared_Memory_A]...
2026-12-25 18:03:18,054 [INFO] [AgentWorker][Worker-Thread-2] Process Started. Attempting to lock [Socket_Pool_B]...
2026-12-25 18:03:18,054 [INFO] [AgentWorker] Waiting for worker threads to complete transactions...
2026-12-25 18:03:18,054 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
2026-12-25 18:03:18,055 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
2026-12-25 18:03:18,055 [INFO] [AgentWorker][Worker-Thread-1] Processing critical data in Memory A...
2026-12-25 18:03:18,055 [INFO] [AgentWorker][Worker-Thread-2] Establishing network connections in Pool B...
2026-12-25 18:03:20,056 [INFO] [AgentWorker][Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
2026-12-25 18:03:20,056 [INFO] [AgentWorker][Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
2026-12-25 18:03:20,056 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
2026-12-25 18:03:20,057 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
```

**관제 스크립트는 정상이라고 답함**

```text
learner$ sudo -u agent-admin $B/monitor.sh; echo "종료 코드 $?"
종료 코드 0
```

프로세스와 포트만 보는 점검으로는 이 장애를 잡을 수 없습니다. 그래서 멈춤을 찾는 [`bin/freeze-check.sh`](../bin/freeze-check.sh)를 만들었습니다. 시험을 위해 한도를 20초로 줄였습니다.

```text
learner$ sudo -u agent-admin $B/freeze-check.sh 20; echo "종료 코드 $?"
[WARNING] freeze: 로그 멈춤 39초 (한도 20초), 5초 동안 CPU 0틱
종료 코드 1
```

**두 번째 재현**

```text
learner$ sleep 25; (sudo -u agent-admin $B/run-app.sh 512 20 true 30 $R/dead-2.log 2> /dev/null &); sleep 33
learner$ grep -E 'ACQUIRED|WAITING|결과' $R/dead-2.log
2026-12-25 18:04:31,222 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
2026-12-25 18:04:31,222 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
2026-12-25 18:04:33,223 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
2026-12-25 18:04:33,223 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=true → 30초 뒤 종료 코드 137: 정한 시간이 다 되어 실험을 끝냄 (앱은 살아 있었음)
```

## 3. Root Cause Analysis

로그에서 두 스레드가 잠근 것과 기다리는 것을 정리했습니다.

| 스레드 | 이미 쥔 것 | 기다리는 것 | 그것을 쥔 쪽 |
|---|---|---|---|
| Worker-Thread-1 | `Shared_Memory_A` | `Socket_Pool_B` | Thread-2 |
| Worker-Thread-2 | `Socket_Pool_B` | `Shared_Memory_A` | Thread-1 |

```text
Thread-1 ──(기다림)──▶ Socket_Pool_B ──(쥐고 있음)──▶ Thread-2
   ▲                                                     │
   └──(쥐고 있음)── Shared_Memory_A ◀──(기다림)──────────┘
```

서로 상대가 놓기를 기다리는 원이 만들어졌습니다. 둘 다 "일을 마쳐야 놓는데, 일을 마치려면 상대 것이 필요한" 상태라 저절로 풀리지 않습니다.

교착 상태는 네 조건이 **모두** 맞을 때만 생깁니다. 로그와 하나씩 맞춰 봤습니다.

| 조건 | 이 앱에서 | 근거 |
|---|---|---|
| 상호 배제: 한 번에 하나만 쓸 수 있음 | 해당 | `Strict resource locking is enabled` |
| 점유와 대기: 쥔 채로 다른 것을 기다림 | 해당 | `(Holding...)` 뒤에 `WAITING` |
| 빼앗을 수 없음 | 해당 | 시간이 지나도 `BLOCKED`가 풀리지 않음 |
| 원형 대기 | 해당 | 위 그림 |

두 스레드가 **서로 다른 순서로 잠근 것**(1번은 A→B, 2번은 B→A)이 원형 대기를 만들었습니다. 여기까지가 로그로 확인한 것이고, 코드의 어느 줄인지는 분해하지 않아 알 수 없습니다.

본 스레드도 `futex_wait`에 있는 것은 `Waiting for worker threads to complete`라는 로그대로 두 스레드가 끝나기를 기다리기 때문입니다. 그래서 앱 전체가 멈춥니다.

## 4. Workaround & Verification

`MULTI_THREAD_ENABLE=false`로 실행했습니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 20 false 40 $R/dead-3.log 2> /dev/null &); sleep 1
learner$ sudo -u agent-admin $B/watch-app.sh 5 7
TIME     PIDS             RSS_MB    CPU%  THR
18:05:03 544,545            73.2     0.6    4
18:05:08 544,545            98.2     0.4    4
18:05:13 544,545           148.2     1.0    4
18:05:18 544,545           198.2     0.6    4
18:05:23 544,545           223.2     0.8    4
18:05:28 544,545           273.2     0.4    4
18:05:33 544,545           323.2     0.6    4
learner$ sleep 6; grep -E 'THREAD|Scheduler|결과' $R/dead-3.log
   ... MEMORY_LIMIT=512MB, CPU_MAX_OCCUPY=20%, MULTI_THREAD_ENABLE=False
 [ THREAD ] Concurrency: False 		[ OK ]
2026-12-25 18:04:59,319 [INFO] [Scheduler] Task Scheduler Initialized.
2026-12-25 18:04:59,320 [INFO] [Scheduler] Registered Tasks: ['Thread-A', 'Thread-B', 'Thread-C']
2026-12-25 18:04:59,320 [INFO] [Scheduler] Starting task execution...
2026-12-25 18:05:00,077 [INFO] [Scheduler] All tasks completed.
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=false → 40초 뒤 종료 코드 137: 정한 시간이 다 되어 실험을 끝냄 (앱은 살아 있었음)
learner$ grep -cE 'WAITING|BLOCKED' $R/dead-3.log
0
```

같은 `freeze-check.sh`가 정상인 앱을 멈췄다고 잘못 말하지 않는지도 확인했습니다.

```text
learner$ sleep 5; (sudo -u agent-admin $B/run-app.sh 512 20 false 45 $R/dead-5.log 2> /dev/null &); sleep 30
learner$ sudo -u agent-admin $B/freeze-check.sh 20; echo "종료 코드 $?"
[OK] 로그 멈춤 1초 (한도 20초), 5초 동안 CPU 5틱
종료 코드 0
learner$ sleep 12
```

### 전과 후

| `MULTI_THREAD_ENABLE` | 작업 | 메모리·로그 | 멈춤 |
|---|---|---|---|
| true (1회, 2회) | 끝나지 않음 | 시작하고 10초쯤부터 변화 없음 | 있음 |
| **false** | `All tasks completed` | 계속 변함 | 없음 |

한 번에 하나씩 실행하면 다른 것을 쥔 채 기다리는 상대가 없으므로 원형 대기가 생길 수 없습니다. 대신 작업을 동시에 처리하는 이점을 포기합니다.

### 이미 멈춘 앱을 푸는 방법

이 앱은 `SIGINT`(Ctrl+C)를 받으면 "정상 종료한다"고 적기만 하고 프로세스가 남았습니다. `SIGTERM`으로는 끝났습니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 20 true 60 $R/dead-4.log 2> /dev/null &); sleep 11
learner$ sudo pkill -INT -f "^/home/agent-admin/agent-app/agent-app-leak"; sleep 3; tail -n 1 $R/dead-4.log
[PYI-703:ERROR] Failed to execute script 'os_pbl' due to unhandled exception!
learner$ pgrep -c -f "^/home/agent-admin/agent-app/agent-app-leak"
2
learner$ sudo pkill -TERM -f "^/home/agent-admin/agent-app/agent-app-leak"; sleep 2; tail -n 1 $R/dead-4.log
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=true → 14초 뒤 종료 코드 143: SIGTERM(15)을 받고 종료
```

### 근본 해결

개발팀에 요청할 것을 효과가 큰 순서로 적습니다. 네 조건 중 하나만 깨면 됩니다.

| 방법 | 깨는 조건 | 장단점 |
|---|---|---|
| **모든 스레드가 같은 순서로 잠그기** (항상 A → B) | 원형 대기 | 가장 확실하고 비용이 없음. 새 코드도 규칙을 지켜야 함 |
| 기다리는 시간을 정하고, 넘으면 쥔 것을 놓고 다시 시도 | 점유와 대기 | 규칙을 못 지킨 곳도 풀림. 되풀이로 느려질 수 있음 |
| 필요한 것을 한꺼번에 잠그기 | 점유와 대기 | 단순하지만 오래 쥐게 되어 동시성이 줄어듦 |

### 일찍 알아차리기: 관제 개선안

| 점검 | 주기 | 임계치 | 알림 조건 | 잡는 장애 |
|---|---|---|---|---|
| `monitor.sh` (지금) | 1분 | 프로세스·포트 | 종료 코드 1이면 바로 | 죽은 앱 |
| `freeze-check.sh` (추가) | 1분 | 로그가 60초 넘게 그대로이고, 5초 동안 CPU가 1틱(0.01초) 이하 | 한 번이면 경고, **2번 연속이면 호출** | 교착 상태 |
| 앱의 RSS (추가) | 1분 | `MEMORY_LIMIT`의 80% (512라면 약 400MB) | 3번 연속이면 경고 | 메모리 누수 |

```text
* * * * * /home/agent-admin/agent-app/bin/monitor.sh      > /dev/null 2>> /var/log/agent-app/cron-error.log
* * * * * /home/agent-admin/agent-app/bin/freeze-check.sh > /dev/null 2>> /var/log/agent-app/cron-error.log
```

- **왜 60초인가:** 정상인 앱은 3초마다 기록합니다. 20번을 거른 셈이라 잠깐 느려진 것과 확실히 구별됩니다.
- **왜 CPU도 보나:** 로그만 보면 오래 걸리는 계산을 멈춤으로 잘못 알 수 있습니다. 계산 중이면 CPU를 씁니다.
- **한계:** 외부 응답을 오래 기다리는 앱도 로그가 멈추고 CPU를 쓰지 않습니다. 그런 앱에는 실제 요청을 보내 답을 받는 점검이 더 맞습니다.
- **메모리의 80%인 이유:** 초당 약 8MB씩 늘므로 400MB에서 512MB까지 약 13초뿐입니다. 1분 간격으로는 놓칠 수 있어, 이 앱처럼 빠른 누수에는 앱 안에서 80%에 경고를 남기는 편이 확실합니다.
