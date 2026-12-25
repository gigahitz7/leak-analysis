# [장애] 메모리 한도에 닿으면 앱이 스스로 강제 종료됨

| 항목 | 내용 |
|---|---|
| 라벨 | `bug` `memory` `priority: high` |
| 담당 | 앱 개발팀(근본 해결), 운영(임시 조치) |
| 상태 | 임시 조치로 해소, 근본 해결 대기 |
| 심각도 | 높음. 서비스가 완전히 멈춤 |
| 재현율 | 3번 중 3번 |
| 환경 | Ubuntu 24.04, x86_64, 앱 실행 계정 `agent-admin` |
| 조건 | `MEMORY_LIMIT`가 100 또는 200(MB) |

## 1. Description

실행하고 약 11초가 지나면 앱이 아무 요청이 없어도 사라집니다. 그동안 메모리가 약 3초마다 25MB씩 늘고, `MEMORY_LIMIT`에 닿는 순간 `SIGKILL`로 끝납니다.

재현 방법은 다음과 같습니다. `run-app.sh`는 환경 변수를 넣어 실행하고 끝난 이유를 적는 [도우미](../bin/run-app.sh)입니다. 인자는 `MEMORY_LIMIT`, `CPU_MAX_OCCUPY`, `MULTI_THREAD_ENABLE`, 최대 시간(초), 로그 파일입니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 100 20 false 60 $R/oom-1.log 2> /dev/null &); sleep 1
learner$ sudo -u agent-admin $B/watch-app.sh 2 10
TIME     PIDS             RSS_MB    CPU%  THR
17:33:36 324,325            48.0     0.5    2
17:33:38 324,325            48.0     0.0    2
17:33:40 324,325            73.0     0.5    2
17:33:42 324,325            98.0     0.5    2
17:33:44 324,325            98.0     0.0    2
17:33:46 프로세스 없음
```

## 2. Evidence & Logs

**앱 프로세스만 잰 값.** 위 표에서 `RSS_MB`(실제로 차지한 메모리)가 계단처럼 오르기만 하고 한 번도 내려가지 않다가, 프로세스가 없어졌습니다. CPU는 거의 쓰지 않습니다.

### 메모리 증가 그래프

앱 로그의 `Current Heap`을 그대로 그렸습니다. 시간은 첫 기록을 2초로 맞춘 실행 후 경과 시간이고, █ 하나가 25MB입니다. 원본은 [`evidence/oom-1.log`](../evidence/oom-1.log), [`oom-4.log`](../evidence/oom-4.log)입니다.

`MEMORY_LIMIT=100`: 한도에 닿자 종료

```text
   2초   25MB █
   5초   50MB ██
   8초   75MB ███
  11초  100MB ████
       ✕ MemoryGuard가 종료 (SIGKILL)
```

`MEMORY_LIMIT=512`: 한도에 닿자 캐시를 비우고 계속

```text
   2초   25MB █
   5초   50MB ██
   8초   75MB ███
  11초  100MB ████
  14초  125MB █████
  17초  150MB ██████
  20초  175MB ███████
  23초  200MB ████████
  26초  225MB █████████
  29초  250MB ██████████
  32초  275MB ███████████
  35초  300MB ████████████
  38초  325MB █████████████
  41초  350MB ██████████████
  44초  375MB ███████████████
  47초  400MB ████████████████
  50초  425MB █████████████████
  53초  450MB ██████████████████
  56초  475MB ███████████████████
  59초  500MB ████████████████████
  62초  525MB █████████████████████
  67초   25MB █
  70초   50MB ██
  73초   75MB ███
  76초  100MB ████
  79초  125MB █████
  82초  150MB ██████
  85초  175MB ███████
  88초  200MB ████████
  91초  225MB █████████
  94초  250MB ██████████
  97초  275MB ███████████
```

```mermaid
xychart-beta
    title "MEMORY_LIMIT=512, Current Heap (MB)"
    x-axis "elapsed (s)" [2, 5, 8, 11, 14, 17, 20, 23, 26, 29, 32, 35, 38, 41, 44, 47, 50, 53, 56, 59, 62, 67, 70, 73, 76, 79, 82, 85, 88, 91, 94, 97]
    y-axis "MB" 0 --> 550
    line [25, 50, 75, 100, 125, 150, 175, 200, 225, 250, 275, 300, 325, 350, 375, 400, 425, 450, 475, 500, 525, 25, 50, 75, 100, 125, 150, 175, 200, 225, 250, 275]
```

기울기는 두 경우 모두 3초에 25MB, 초당 약 8MB로 같습니다. 한도만 다를 뿐 쌓이는 속도는 그대로라는 뜻입니다. 이 속도면 남은 시간을 미리 계산할 수 있습니다. 예를 들어 한도 200은 200 ÷ 25 = 8번째 기록에서 닿고, 실제로 23초 만에 종료되었습니다.

**앱이 남긴 로그**

```text
learner$ sed -n '/STARTING/,$p' $R/oom-1.log
 >>> SYSTEM STATUS: STABLE. STARTING WORKLOAD MONITORING...
==================================================

2026-12-25 17:33:35,406 [INFO] [MemoryWorker] Current Heap: 25MB
2026-12-25 17:33:38,419 [INFO] [MemoryWorker] Current Heap: 50MB
2026-12-25 17:33:41,432 [INFO] [MemoryWorker] Current Heap: 75MB
2026-12-25 17:33:44,446 [INFO] [MemoryWorker] Current Heap: 100MB
2026-12-25 17:33:44,446 [CRITICAL] [MemoryGuard] Memory limit exceeded (100MB >= 100MB) / (Recommend Over 256MB)
2026-12-25 17:33:44,446 [CRITICAL] [MemoryGuard] Self-terminating process 325 to prevent system instability.
[결과] MEMORY_LIMIT=100 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=false → 11초 뒤 종료 코드 137: SIGKILL(9)을 받고 종료
```

로그의 `Current Heap`과 바깥에서 잰 RSS가 함께 올라갑니다. 앱이 말하는 값이 실제 메모리와 맞는다는 뜻입니다.

### `monitor.sh`로 메모리를 뽑는 방법

[`bin/monitor.sh`](../bin/monitor.sh)는 `agent-admin`으로 실행하며, 한 번 실행할 때마다 `/var/log/agent-app/monitor.log`에 한 줄을 남깁니다.

```bash
sudo -u agent-admin /home/agent-admin/agent-app/bin/monitor.sh    # 한 번 점검
sudo tail -n 4 /var/log/agent-app/monitor.log                     # 결과 보기
sudo grep -oE 'MEM:[0-9.]+' /var/log/agent-app/monitor.log        # 메모리 값만 뽑기
```

| 항목 | 뽑는 곳 | 계산 |
|---|---|---|
| PID | `pgrep -o -u agent-admin -f 경로` | 먼저 뜬 본 프로세스 |
| CPU | `/proc/stat`을 1초 간격으로 두 번 | (전체 − 쉬는 시간) ÷ 전체 |
| **MEM** | `/proc/meminfo` | (`MemTotal` − `MemAvailable`) ÷ `MemTotal` |
| DISK_USED | `df -P /` | 사용률 칸 |

이 실험에서는 두 번째 재현 때 2.5초 간격으로 네 번 실행해 10.0% → 10.3% → 10.6% → 10.7%로 오르는 것을 확인했습니다(아래 출력). 이 값은 **서버 전체**라서, 앱 하나의 값은 `ps`의 RSS를 3초 안팎으로 재는 [`bin/watch-app.sh`](../bin/watch-app.sh)로 따로 뽑았습니다.

**관제 스크립트로 본 서버 전체 값.** 4-3 미션의 `monitor.sh`를 앱이 도는 동안 네 번 실행했습니다. 두 번째 재현입니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 100 20 false 60 $R/oom-2.log 2> /dev/null &); sleep 2
learner$ for i in 1 2 3 4; do sudo -u agent-admin $B/monitor.sh > /dev/null; sleep 1.5; done
learner$ sleep 4; sudo -u agent-admin $B/monitor.sh; echo "종료 코드 $?"
[ERROR] process: 애플리케이션 프로세스가 없습니다 (^/home/agent-admin/agent-app/agent-app-leak)
종료 코드 1
learner$ sudo tail -n 4 /var/log/agent-app/monitor.log
[2026-12-25 17:33:49] PID:424 CPU:0.5% MEM:10.0% DISK_USED:24%
[2026-12-25 17:33:52] PID:424 CPU:1.0% MEM:10.3% DISK_USED:24%
[2026-12-25 17:33:54] PID:424 CPU:0.5% MEM:10.6% DISK_USED:24%
[2026-12-25 17:33:57] PID:424 CPU:0.5% MEM:10.7% DISK_USED:24%
learner$ grep -E 'CRITICAL|결과' $R/oom-2.log
2026-12-25 17:33:57,714 [CRITICAL] [MemoryGuard] Memory limit exceeded (100MB >= 100MB) / (Recommend Over 256MB)
2026-12-25 17:33:57,714 [CRITICAL] [MemoryGuard] Self-terminating process 425 to prevent system instability.
[결과] MEMORY_LIMIT=100 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=false → 11초 뒤 종료 코드 137: SIGKILL(9)을 받고 종료
```

앱이 죽은 뒤의 점검은 `[ERROR] process`와 종료 코드 1로 알아차렸습니다. 서버 전체 메모리에서는 앱이 늘린 양이 1% 안팎이라 다른 프로그램의 변화에 묻힐 수 있습니다. 누수를 찾을 때는 **프로세스 하나의 값**을 봐야 합니다.

**커널이 죽인 것인지 확인.** 종료 코드 137(128+9)은 커널의 OOM Killer가 죽였을 때도 나옵니다. 둘을 구별해야 합니다.

```text
learner$ free -m | head -n 2
               total        used        free      shared  buff/cache   available
Mem:            8023         758        1581          50        6217        7264
learner$ sudo grep -ciE "out of memory|oom-kill" /var/log/syslog
0
```

서버에는 쓸 수 있는 메모리가 넉넉하고 시스템 로그에도 커널의 기록이 없습니다. 앱 로그의 `Self-terminating process`까지 합치면, **커널이 아니라 앱의 보호 장치(MemoryGuard)가 스스로 끝낸 것**입니다.

## 3. Root Cause Analysis

확인한 사실과 추론을 나눠 적습니다. 과제 규칙에 따라 실행 파일을 분해하지 않았습니다.

| 구분 | 내용 |
|---|---|
| 확인 | 일정한 간격으로 같은 크기(25MB)씩 늘고, 줄어드는 때가 없음 |
| 확인 | 늘어난 값이 `MEMORY_LIMIT` 이상이 되면 바로 종료됨 (`100MB >= 100MB`) |
| 확인 | 외부 요청을 보내지 않았는데도 늘어남 |
| 추론 | 주기적인 작업이 데이터를 쌓으면서 다 쓴 것을 놓지 않음(메모리 누수). 목록이나 캐시에 계속 더하기만 하고 지우지 않는 모양과 같음 |

**왜 메모리가 돌아오지 않나.** 자동으로 메모리를 치워 주는 언어도 "아무도 가리키지 않는 것"만 치웁니다. 전역 목록이나 캐시가 계속 가리키고 있으면 프로그램에는 쓸모없는 데이터라도 살아 있는 것으로 봅니다. 그래서 **한도 없는 캐시는 누수와 같습니다.**

**커널의 종료와 앱의 종료 구분.** 커널의 OOM Killer는 서버의 메모리가 바닥나 더 내줄 수 없을 때만 나서고 `dmesg`나 시스템 로그에 `Out of memory: Killed process`를 남깁니다. 이번에는 남은 메모리가 7GB였고 그런 기록이 없으며, 앱이 정한 값(`MEMORY_LIMIT`)에서 정확히 멈췄습니다.

**왜 스스로 죽게 만들었나.** 그대로 두면 서버 전체의 메모리가 바닥나 커널이 다른 프로세스까지 고르게 됩니다. 앱 하나가 먼저 끝나는 편이 피해가 작습니다. 종료는 장애의 원인이 아니라 **피해를 막은 결과**이고, 고칠 것은 계속 늘어나는 메모리입니다.

## 4. Workaround & Verification

### 한도를 200으로 올림

```text
learner$ (sudo -u agent-admin $B/run-app.sh 200 20 false 60 $R/oom-3.log 2> /dev/null &); sleep 30
learner$ grep -E 'CRITICAL|결과' $R/oom-3.log
2026-12-25 17:34:26,602 [CRITICAL] [MemoryGuard] Memory limit exceeded (200MB >= 200MB) / (Recommend Over 256MB)
2026-12-25 17:34:26,602 [CRITICAL] [MemoryGuard] Self-terminating process 592 to prevent system instability.
[결과] MEMORY_LIMIT=200 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=false → 23초 뒤 종료 코드 137: SIGKILL(9)을 받고 종료
```

더 오래 버텼지만 결국 같은 방식으로 죽었습니다. 한도를 두 배로 올리자 시간도 약 두 배가 되었습니다. 한도를 올리는 것은 **시간을 버는 일**일 뿐입니다.

### 한도를 권장값(256MB 초과)인 512로 올림

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 20 false 100 $R/oom-4.log 2> /dev/null &); sleep 1
learner$ sudo -u agent-admin $B/watch-app.sh 6 16
TIME     PIDS             RSS_MB    CPU%  THR
17:34:40 604,605            73.1     0.8    4
17:34:46 604,605           123.1     0.8    4
17:34:52 604,605           173.1     1.2    4
17:34:58 604,605           223.1     0.5    4
17:35:04 604,605           273.1     0.8    4
17:35:10 604,605           323.2     1.0    4
17:35:16 604,605           373.2     0.8    4
17:35:22 604,605           423.2     0.7    4
17:35:28 604,605           473.2     1.0    4
17:35:34 604,605           523.2     1.0    4
17:35:40 604,605            23.1     1.0    4
17:35:46 604,605            73.1     1.0    4
17:35:52 604,605           123.1     0.7    4
17:35:58 604,605           173.1     1.2    4
17:36:04 604,605           223.1     0.7    4
17:36:10 604,605           273.1     0.8    4
learner$ sleep 6; grep -E 'Reached|Flushed|RECOVERED|CRITICAL|결과' $R/oom-4.log
2026-12-25 17:35:36,634 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
2026-12-25 17:35:36,654 [INFO] [System] Memory Cache Flushed. Process Stabilized.
>>> [SYSTEM] MEMORY RECOVERED (Cache Cleared) <<<
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=false → 100초 뒤 종료 코드 137: 정한 시간이 다 되어 실험을 끝냄 (앱은 살아 있었음)
```

이번에는 한도에 닿자 앱이 캐시를 비워 메모리가 처음 수준으로 떨어졌고, 100초 동안 죽지 않았습니다.

### 전과 후

| `MEMORY_LIMIT` | 버틴 시간 | 한도에 닿았을 때 | 종료 |
|---|---|---|---|
| 100 (1회) | 11초 | MemoryGuard가 강제 종료 | 137 |
| 100 (2회) | 11초 | 같음 | 137 |
| 200 | 23초 | 같음 | 137 |
| **512** | 100초 넘게 | 캐시를 비우고 계속 실행 | 실험을 끝낼 때까지 살아 있음 |

### 남은 위험과 근본 해결

- 512에서도 메모리는 500MB 넘게 올랐다가 떨어지기를 되풀이합니다. **증상이 관리될 뿐 원인은 그대로**입니다. 이 서버에서 앱을 여럿 띄우면 각각 500MB를 쓸 수 있다고 보고 계산해야 합니다.
- 개발팀에 요청할 것: 캐시의 최대 개수나 유효 시간을 정하고, 한도에 닿기 전(예: 80%)에 오래된 것부터 지우기
- 운영에서 할 것: `MEMORY_LIMIT=512` 적용, 앱의 RSS가 400MB를 넘으면 알림, 죽었을 때 자동으로 다시 실행. 단 자동 재실행만 넣으면 누수가 가려지므로 재실행 횟수도 함께 기록
