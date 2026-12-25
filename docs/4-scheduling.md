# 보너스: 작업 순서로 추정한 스케줄링 방식

## 1. 관찰

정상 설정(`512 / 20 / false`)에서 앱은 작업 셋을 등록하고 실행합니다.

```text
learner$ (sudo -u agent-admin $B/run-app.sh 512 20 false 6 $R/sched-1.log 2> /dev/null &); sleep 8
learner$ grep -E 'Scheduler|Thread-[ABC]' $R/sched-1.log
2026-12-25 17:42:50,925 [INFO] [Scheduler] Task Scheduler Initialized.
2026-12-25 17:42:50,925 [INFO] [Scheduler] Registered Tasks: ['Thread-A', 'Thread-B', 'Thread-C']
2026-12-25 17:42:50,925 [INFO] [Scheduler] Starting task execution...
2026-12-25 17:42:50,925 [INFO] [Thread-B] Task Started. Calculating... (20%)
2026-12-25 17:42:50,976 [INFO] [Thread-B] Calculating... (40%)
2026-12-25 17:42:51,026 [INFO] [Thread-B] Calculating... (60%)
2026-12-25 17:42:51,077 [INFO] [Thread-B] Calculating... (80%)
2026-12-25 17:42:51,127 [INFO] [Thread-B] Task Completed. (100%)
2026-12-25 17:42:51,178 [INFO] [Thread-C] Task Started. Calculating... (20%)
2026-12-25 17:42:51,228 [INFO] [Thread-C] Calculating... (40%)
2026-12-25 17:42:51,279 [INFO] [Thread-C] Calculating... (60%)
2026-12-25 17:42:51,329 [INFO] [Thread-C] Calculating... (80%)
2026-12-25 17:42:51,380 [INFO] [Thread-C] Task Completed. (100%)
2026-12-25 17:42:51,430 [INFO] [Thread-A] Task Started. Calculating... (20%)
2026-12-25 17:42:51,481 [INFO] [Thread-A] Calculating... (40%)
2026-12-25 17:42:51,531 [INFO] [Thread-A] Calculating... (60%)
2026-12-25 17:42:51,582 [INFO] [Thread-A] Calculating... (80%)
2026-12-25 17:42:51,633 [INFO] [Thread-A] Task Completed. (100%)
2026-12-25 17:42:51,683 [INFO] [Scheduler] All tasks completed.
```

우연인지 보려고 다섯 번 더 실행했습니다.

```text
learner$ for i in 2 3 4 5 6; do sudo -u agent-admin $B/run-app.sh 512 20 false 5 $R/sched-$i.log 2> /dev/null; grep -oE 'Thread-[ABC]. Task Started' $R/sched-$i.log | cut -c1-8 | paste -sd' '; sleep 1; done
Thread-B Thread-C Thread-A
Thread-B Thread-C Thread-A
Thread-B Thread-C Thread-A
Thread-B Thread-C Thread-A
Thread-B Thread-C Thread-A
```

## 2. 추정: 비선점 우선순위 스케줄링

| 방식 | 이 방식이라면 보여야 할 것 | 실제 | 판단 |
|---|---|---|---|
| Round-Robin | 정해진 시간마다 바뀌어 A·B·C의 진행률이 섞임 | 하나가 100%가 된 뒤에 다음이 시작 | 아님 |
| FCFS (먼저 온 순서) | 등록한 순서인 A → B → C | 늘 B → C → A | 맞지 않음 |
| **Priority (우선순위)** | 등록 순서와 다르고, 매번 같은 순서 | 여섯 번 모두 B → C → A | **가장 잘 맞음** |

실행 중에 다른 작업으로 바뀌지 않았으므로 **비선점**입니다. 우선순위는 B > C > A로 추정합니다.

**확신할 수 없는 부분**

- 로그에 우선순위 값이 나오지 않습니다. 등록 목록의 순서와 실제로 도착한 순서가 다르다면 FCFS로도 설명됩니다.
- 짧은 작업부터 하는 방식(SJF)도 등록과 다른 순서를 만듭니다. 다만 세 작업이 모두 5단계이고 걸린 시간도 같아서, 길이로 순서가 정해졌다고 볼 근거가 없습니다.
- 확실히 하려면 작업 하나의 우선순위만 바꿔 순서가 바뀌는지 봐야 하는데, 이 앱에는 그런 설정이 없습니다.

## 3. 장단점과 어울리는 구조

| 방식 | 장점 | 단점 | 어울리는 곳 |
|---|---|---|---|
| Round-Robin | 모두 조금씩 진행해 첫 응답이 빠름 | 바꿀 때마다 비용이 들고, 전체를 끝내는 시간은 늘어남 | 여러 사람이 동시에 쓰는 웹 서버, 대화형 서비스 |
| FCFS | 단순하고 공평하며 순서를 예측할 수 있음 | 긴 작업 하나가 뒤를 모두 막음 | 순서가 중요한 대기열, 밤에 돌리는 일괄 작업 |
| Priority (비선점) | 급한 일부터 처리하고, 실행 중에는 바뀌지 않아 잠금이 단순함 | 낮은 우선순위가 계속 밀릴 수 있음(기아). 긴 작업이 시작되면 급한 일도 기다림 | 결제나 알림처럼 급한 정도가 다른 백그라운드 작업 처리기 |

기아는 기다린 시간만큼 우선순위를 올려 주는 방법(에이징)으로 막습니다.

**이 앱에 대한 의견:** 짧은 작업 셋을 차례로 끝내는 구조라 비선점 우선순위가 어울립니다. 만약 사용자의 요청을 직접 받는 서비스로 바뀐다면, 긴 작업 하나가 모두를 막지 않도록 Round-Robin이나 작업별 스레드로 바꾸는 편이 낫습니다. 그때는 [3번 리포트](3-deadlock.md)의 잠금 순서 문제를 먼저 해결해야 합니다.
