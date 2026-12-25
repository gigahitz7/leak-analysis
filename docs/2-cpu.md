# [장애] CPU 한도를 높게 주면 30초쯤 뒤 앱이 종료됨

| 항목 | 내용 |
|---|---|
| 라벨 | `bug` `cpu` `config` |
| 담당 | 앱 개발팀(근본 해결), 운영(임시 조치) |
| 상태 | 임시 조치로 해소, 근본 해결 대기 |
| 심각도 | 높음. 서비스가 완전히 멈춤 |
| 재현율 | 2번 중 2번 |
| 환경 | Ubuntu 24.04, x86_64, 코어 2개, 앱 실행 계정 `agent-admin` |
| 조건 | `CPU_MAX_OCCUPY=100` (메모리는 512로 넉넉히 두어 1번 장애와 섞이지 않게 함) |

## 1. Description

앱이 기록하는 CPU 부하가 5%에서 계속 오르다가 50%를 넘는 순간 `CPU Threshold Violated!`를 남기고 `SIGTERM`으로 끝납니다. 한도를 100%로 허용했는데도 50%에서 죽는 점이 혼란스럽습니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 100 false 90 $R/cpu-1.log 2> /dev/null &); sleep 1
learner$ sudo -u agent-admin $B/watch-app.sh 3 25
TIME     PIDS             RSS_MB    CPU%  THR
17:36:21 863,864            23.0     0.3    2
17:36:24 863,864            23.0     0.3    2
17:36:27 863,864            23.0     0.3    2
17:36:30 863,864            23.0     0.7    2
17:36:33 863,864            23.0     1.0    2
17:36:36 863,864            23.0     1.3    2
17:36:39 863,864            23.0     1.3    2
17:36:42 863,864            23.0     1.3    2
17:36:45 863,864            23.0     1.3    2
17:36:48 863,864            23.0     1.7    2
17:36:51 프로세스 없음
```

## 2. Evidence & Logs

**앱이 남긴 로그**

```text
learner$ grep -E 'LIMIT=|CPU    |CpuWorker|Terminated|결과' $R/cpu-1.log
   ... MEMORY_LIMIT=512MB, CPU_MAX_OCCUPY=100%, MULTI_THREAD_ENABLE=False
 [ CPU    ] Limit: 100%  		[ WARNING: Recommend Under 50% ]
2026-12-25 17:36:19,311 [INFO] [CpuWorker] Started. Maximum CPU Limit: 100%
2026-12-25 17:36:19,312 [INFO] [CpuWorker] Current Load: 5.00%
2026-12-25 17:36:22,413 [INFO] [CpuWorker] Current Load: 7.36%
2026-12-25 17:36:25,514 [INFO] [CpuWorker] Current Load: 13.47%
2026-12-25 17:36:28,615 [INFO] [CpuWorker] Current Load: 21.72%
2026-12-25 17:36:31,716 [INFO] [CpuWorker] Current Load: 30.36%
2026-12-25 17:36:34,817 [INFO] [CpuWorker] Current Load: 31.05%
2026-12-25 17:36:37,918 [INFO] [CpuWorker] Current Load: 39.41%
2026-12-25 17:36:41,019 [INFO] [CpuWorker] Current Load: 41.35%
2026-12-25 17:36:44,120 [INFO] [CpuWorker] Current Load: 41.63%
2026-12-25 17:36:47,224 [INFO] [CpuWorker] Current Load: 49.87%
2026-12-25 17:36:50,325 [INFO] [CpuWorker] Current Load: 56.35%
2026-12-25 17:36:50,425 [CRITICAL] [CpuWorker] CPU Threshold Violated! (56.349999999999994%).
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false → 33초 뒤 종료 코드 143: SIGTERM(15)을 받고 종료
```

종료 코드 143은 128+15, 곧 `SIGTERM`을 받고 끝났다는 뜻입니다.

**두 번째 재현.** 이번에는 도는 동안 `top`, `ps`, `monitor.sh`로 함께 봤습니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 100 false 90 $R/cpu-2.log 2> /dev/null &); sleep 24
learner$ top -b -n 2 -d 2 -p $(pgrep -d, -f "^/home/agent-admin/agent-app/agent-app-leak") | tail -n 3
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
   1033 agent-a+  20   0    2972   2168   1944 S   0.0   0.0   0:00.05 agent-a+
   1034 agent-a+  30  10   27108  21308  11676 S   0.0   0.3   0:00.17 agent-a+
learner$ ps -o pid,ni,stat,pcpu,time,args -C agent-app-leak
    PID  NI STAT %CPU     TIME COMMAND
    604   0 Z     0.0 00:00:00 [agent-app-leak] <defunct>
    605  10 ZN    0.5 00:00:00 [agent-app-leak] <defunct>
   1033   0 S     0.1 00:00:00 /home/agent-admin/agent-app/agent-app-leak
   1034  10 SN    0.6 00:00:00 /home/agent-admin/agent-app/agent-app-leak
learner$ sudo -u agent-admin $B/monitor.sh; sudo tail -n 1 /var/log/agent-app/monitor.log
[2026-12-25 17:37:19] PID:1033 CPU:3.0% MEM:8.2% DISK_USED:24%
learner$ sleep 20; grep -E 'CpuWorker' $R/cpu-2.log | tail -n 3; tail -n 1 $R/cpu-2.log
2026-12-25 17:37:18,481 [INFO] [CpuWorker] Current Load: 44.62%
2026-12-25 17:37:21,582 [INFO] [CpuWorker] Current Load: 54.13%
2026-12-25 17:37:21,683 [CRITICAL] [CpuWorker] CPU Threshold Violated! (54.129999999999995%).
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false → 30초 뒤 종료 코드 143: SIGTERM(15)을 받고 종료
```

`<defunct>`로 나온 둘은 앞 실험에서 이미 끝난 프로세스의 흔적(좀비)으로, CPU를 쓰지 않습니다.

**로그와 실제 측정값이 다릅니다.** 종료 직전 앱은 부하가 54~56%라고 적었지만, 운영체제에서 잰 값은 다음과 같습니다.

| 본 곳 | 종료 직전의 값 |
|---|---|
| 앱 로그 `Current Load` | 56.35% (1회), 54.13% (2회) |
| `/proc`로 3초마다 잰 앱의 CPU (`watch-app.sh`) | 1.7% (1회) |
| `top`과 `ps`의 앱 프로세스 | 0.0%, 0.6% (2회) |
| `monitor.sh`의 서버 전체 CPU | 3.0% (2회) |

처음에는 측정 방법이 틀렸는지 의심했습니다. 같은 도구가 CPU를 정말 쓰는 프로그램은 제대로 재는지 확인했습니다.

```text
learner$ (timeout 6 yes > /dev/null &); sleep 1; top -b -n 2 -d 2 -p $(pgrep -x yes) | tail -n 1
   1082 learner   20   0    3136   1844   1724 R  99.5   0.0   0:03.20 yes
```

각 명령의 역할은 다음과 같습니다.

| 명령 | 옵션의 뜻 | 여기서 맡은 일 |
|---|---|---|
| `top -b -n 2 -d 2 -p PID` | 화면 대신 글자로(`-b`), 2번(`-n`), 2초 간격(`-d`), 이 프로세스만(`-p`) | 지금 순간의 CPU. 첫 번째 값은 기준이 없어 두 번째만 씀 |
| `ps -o pcpu,time` | 보고 싶은 칸만 | 시작부터 지금까지의 평균과 누적 CPU 시간 |
| `watch-app.sh 3 25` | 3초 간격으로 25번 | 구간마다 쓴 CPU. 추세를 봄 |
| `yes` | | CPU를 끝까지 쓰는 비교 대상 |

`yes`는 100% 가까이로 나옵니다. 측정 도구는 정상입니다.

## 3. Root Cause Analysis

| 구분 | 내용 |
|---|---|
| 확인 | 앱이 스스로 계산한 `Current Load`가 50%를 넘으면 종료됨. 56.35%와 54.13%에서 종료 |
| 확인 | `CPU_MAX_OCCUPY=100`이면 부하가 50%를 지나 계속 오름. 시작할 때 `Recommend Under 50%` 경고가 이미 나옴 |
| 확인 | 운영체제가 잰 실제 사용률은 2%도 되지 않아, 서버의 CPU는 남아 있었음 |
| 추론 | 앱 안의 감시 장치(Watchdog)가 고정된 안전선 50%와 `Current Load`를 비교해 `SIGTERM`을 보냄 |
| 추론 | `Current Load`는 실제 점유율이 아니라 앱 안에서 계산한 부하 값임. 과제용 프로그램이라 서버에 부담을 주지 않고 상황을 흉내 낸 것으로 보임 |

**직접 원인은 두 설정의 어긋남입니다.** 사용자가 정하는 한도(`CPU_MAX_OCCUPY`)와 감시 장치의 안전선(50%)이 따로 있어서, 한도를 안전선보다 높게 주면 앱이 한도까지 올라가다가 먼저 죽습니다.

**CPU 과점유가 진짜였다면 무엇이 문제인가.** 한 프로세스가 CPU를 쥐고 있으면 다른 프로세스는 차례를 기다리느라 응답이 늦어집니다. SSH 접속까지 느려져 고치러 들어가기도 어려워집니다. 감시 장치가 앱을 끊는 것은 서버 전체를 지키려는 선택입니다. `SIGTERM`은 `SIGKILL`과 달리 프로그램이 받아서 정리하고 끝낼 기회를 줍니다.

**이 장애가 가르쳐 준 것:** 앱 로그의 숫자를 그대로 믿으면 "서버 CPU가 부족하다"고 잘못 판단해 필요 없는 서버를 늘릴 수 있습니다. **앱의 말과 운영체제의 말을 함께 봐야** 합니다.

## 4. Workaround & Verification

권장값(50 이하)인 50과 20으로 각각 실행했습니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 50 false 80 $R/cpu-3.log 2> /dev/null &); sleep 83
learner$ grep -E 'LIMIT=|Peak|Cooldown|Violated|결과' $R/cpu-3.log
   ... MEMORY_LIMIT=512MB, CPU_MAX_OCCUPY=50%, MULTI_THREAD_ENABLE=False
2026-12-25 17:38:09,194 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
2026-12-25 17:38:43,305 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=false → 80초 뒤 종료 코드 137: 정한 시간이 다 되어 실험을 끝냄 (앱은 살아 있었음)
learner$ (sudo -u agent-admin $B/run-app.sh 512 20 false 60 $R/cpu-4.log 2> /dev/null &); sleep 63
learner$ grep -E 'LIMIT=|Peak|Cooldown|Violated|결과' $R/cpu-4.log
   ... MEMORY_LIMIT=512MB, CPU_MAX_OCCUPY=20%, MULTI_THREAD_ENABLE=False
2026-12-25 17:39:13,659 [INFO] [CpuWorker] Peak reached (20.00%). Starting cooldown...
2026-12-25 17:39:22,962 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
2026-12-25 17:39:35,367 [INFO] [CpuWorker] Peak reached (20.00%). Starting cooldown...
2026-12-25 17:39:44,682 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
2026-12-25 17:39:57,087 [INFO] [CpuWorker] Peak reached (20.00%). Starting cooldown...
[결과] MEMORY_LIMIT=512 CPU_MAX_OCCUPY=20 MULTI_THREAD_ENABLE=false → 60초 뒤 종료 코드 137: 정한 시간이 다 되어 실험을 끝냄 (앱은 살아 있었음)
```

부하가 한도에 닿으면 쉬어 가며(`cooldown`) 5%까지 내렸다가 다시 올립니다.

### 전과 후

| `CPU_MAX_OCCUPY` | 부하가 한도에 닿으면 | 결과 |
|---|---|---|
| 100 (1회, 2회) | 한도에 닿기 전에 안전선 50%를 넘음 | 30여 초 뒤 `SIGTERM` (143) |
| 50 | 50%에서 쉬어 감 | 80초 동안 살아 있음 |
| **20** | 20%에서 쉬어 감 | 60초 동안 살아 있음 |

50도 버티지만 안전선과 맞닿아 있어 조금만 넘쳐도 죽습니다. 운영에는 20~40을 권합니다. 위 기록에서 부하는 3초에 1~10%포인트씩 뛰었으므로(예: 49.87 → 56.35), 안전선 50에서 한 번의 최대 증가폭 10을 뺀 40을 위쪽 한계로 잡았습니다. 낮출수록 안전한 대신 같은 일을 끝내는 데 오래 걸립니다.

### 남은 위험과 근본 해결

- 개발팀에 요청할 것: 한도가 안전선보다 높으면 경고만 하지 말고 **실행 단계에서 거부**하거나 안전선으로 낮추기. 로그의 부하 값이 무엇을 잰 것인지 이름을 분명히 하기
- 운영에서 할 것: 설정 파일에서 50을 넘는 값을 막기. CPU 한도를 확실히 지키게 하려면 앱의 약속 대신 운영체제의 제한(systemd `CPUQuota=`)을 쓰기
- 재실행만으로는 해결되지 않습니다. 같은 설정이면 30여 초마다 되풀이됩니다.
