# Run log

Set the Grafana time range to the times below to review a run.

## e1 / smoke — 2026-11-15 (quick check, not a real benchmark run)

- Start: 2026-11-15T07:30:13Z
- End:   2026-11-15T07:33:02Z
- Command: `./benchmark/run_load.sh e1 smoke "10,50" 60 15 5000`
- Load: 10 and 50 clients per variant, hold 60 s, warmup 15 s, poll every 5000 ms
- Simulated clients reached 50 per variant (checked in Prometheus, same query as the panel)
- `node benchmark/analysis/check_panels.js --last 30m` right after the run:
  18 OK, 1 EMPTY (cAdvisor only), 0 ERROR — PASS
- CSV: `benchmark/results/_smoke/e1-smoke-levels.csv` (moved out of `results/` so it is not counted as a real run)

## Self-Test v3 (Three-Variant Stubs) — 2026-11-24
- Status: self-test PASS 6 of 6 checks
- Tested: Event (6301, 20ms stub), Modular (6311, 30ms stub), Microservices (6321, 45ms stub) on test metrics port 9199
- Loadgen version: `v3-three-variant`
- Checks passed: delivery latency accuracy, equal offered load within 10%, 0 timeouts, monotonic clock sampling, metadata tags, burst mode readiness.


### E1 Baseline — event / run1 (2026-11-26T09:58:43.209Z to 2026-11-26T10:08:12.641Z)
- Variant: event
- Port: 5001
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-event_run1-levels.csv

### E1 Baseline — event / run2 (2026-11-26T10:08:12.643Z to 2026-11-26T10:17:41.793Z)
- Variant: event
- Port: 5001
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-event_run2-levels.csv

### E1 Baseline — event / run3 (2026-11-26T10:17:41.794Z to 2026-11-26T10:27:12.061Z)
- Variant: event
- Port: 5001
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-event_run3-levels.csv

### E1 Baseline — modular / run1 (2026-11-26T10:27:12.063Z to 2026-11-26T10:37:20.137Z)
- Variant: modular
- Port: 5011
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-modular_run1-levels.csv

### E1 Baseline — modular / run2 (2026-11-26T10:37:20.138Z to 2026-11-26T10:47:27.553Z)
- Variant: modular
- Port: 5011
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-modular_run2-levels.csv

### E1 Baseline — modular / run3 (2026-11-26T10:47:27.555Z to 2026-11-26T10:57:38.398Z)
- Variant: modular
- Port: 5011
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-modular_run3-levels.csv

### E1 Baseline — micro / run1 (2026-11-26T10:57:38.400Z to 2026-11-26T11:07:45.413Z)
- Variant: micro
- Port: 5021
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-micro_run1-levels.csv

### E1 Baseline — micro / run2 (2026-11-26T11:07:45.414Z to 2026-11-26T11:17:52.155Z)
- Variant: micro
- Port: 5021
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-micro_run2-levels.csv

### E1 Baseline — micro / run3 (2026-11-26T11:17:52.157Z to 2026-11-26T11:27:58.868Z)
- Variant: micro
- Port: 5021
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-micro_run3-levels.csv

### E1 Baseline — modular / run1 (2026-11-26T12:07:37.736Z to 2026-11-26T12:17:06.210Z)
- Variant: modular
- Port: 5011
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-modular_run1-levels.csv

### E1 Baseline — modular / run2 (2026-11-26T12:17:06.213Z to 2026-11-26T12:26:34.853Z)
- Variant: modular
- Port: 5011
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-modular_run2-levels.csv

### E1 Baseline — modular / run3 (2026-11-26T12:26:34.856Z to 2026-11-26T12:36:03.072Z)
- Variant: modular
- Port: 5011
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-modular_run3-levels.csv

### E1 Baseline — micro / run1 (2026-11-26T12:36:03.075Z to 2026-11-26T12:45:53.111Z)
- Variant: micro
- Port: 5021
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-micro_run1-levels.csv

### E1 Baseline — micro / run2 (2026-11-26T12:45:53.114Z to 2026-11-26T12:55:44.862Z)
- Variant: micro
- Port: 5021
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-micro_run2-levels.csv

### E1 Baseline — micro / run3 (2026-11-26T12:55:44.865Z to 2026-11-26T13:05:26.754Z)
- Variant: micro
- Port: 5021
- Stages: 10,50,100,200
- CSV: benchmark/results/e1-micro_run3-levels.csv

## Self-Test v3 — 2026-12-01
- Result: self-test PASS 6 of 6
- Variants checked: event, modular, micro
- Loadgen version: v3-three-variant


### E1 clean re-run — event / run1 (2026-12-05T13:29:50.889Z to 2026-12-05T13:39:19.630Z)
- Variant: event (ONLY stack up; others stopped — see logs/e1_event_compose_ps.txt)
- Port: 5001 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_event_run1.log
- CSV: benchmark/results/e1-event_run1-levels.csv

### E1 clean re-run — event / run2 (2026-12-05T13:39:24.671Z to 2026-12-05T13:48:53.191Z)
- Variant: event (ONLY stack up; others stopped — see logs/e1_event_compose_ps.txt)
- Port: 5001 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_event_run2.log
- CSV: benchmark/results/e1-event_run2-levels.csv

### E1 clean re-run — event / run3 (2026-12-05T13:48:58.227Z to 2026-12-05T13:58:26.235Z)
- Variant: event (ONLY stack up; others stopped — see logs/e1_event_compose_ps.txt)
- Port: 5001 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_event_run3.log
- CSV: benchmark/results/e1-event_run3-levels.csv

### E1 clean re-run — modular / run1 (2026-12-05T13:58:54.738Z to 2026-12-05T14:08:24.438Z)
- Variant: modular (ONLY stack up; others stopped — see logs/e1_modular_compose_ps.txt)
- Port: 5011 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_modular_run1.log
- CSV: benchmark/results/e1-modular_run1-levels.csv

### E1 clean re-run — modular / run2 (2026-12-05T14:08:29.472Z to 2026-12-05T14:17:57.775Z)
- Variant: modular (ONLY stack up; others stopped — see logs/e1_modular_compose_ps.txt)
- Port: 5011 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_modular_run2.log
- CSV: benchmark/results/e1-modular_run2-levels.csv

### E1 clean re-run — modular / run3 (2026-12-05T14:18:02.680Z to 2026-12-05T14:27:31.133Z)
- Variant: modular (ONLY stack up; others stopped — see logs/e1_modular_compose_ps.txt)
- Port: 5011 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_modular_run3.log
- CSV: benchmark/results/e1-modular_run3-levels.csv

### E1 clean re-run — micro / run1 (2026-12-05T14:28:32.826Z to 2026-12-05T14:38:15.213Z)
- Variant: micro (ONLY stack up; others stopped — see logs/e1_micro_compose_ps.txt)
- Port: 5021 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_micro_run1.log
- CSV: benchmark/results/e1-micro_run1-levels.csv

### E1 clean re-run — micro / run2 (2026-12-05T14:38:20.241Z to 2026-12-05T14:48:02.504Z)
- Variant: micro (ONLY stack up; others stopped — see logs/e1_micro_compose_ps.txt)
- Port: 5021 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_micro_run2.log
- CSV: benchmark/results/e1-micro_run2-levels.csv

### E1 clean re-run — micro / run3 (2026-12-05T14:48:07.603Z to 2026-12-05T14:57:54.275Z)
- Variant: micro (ONLY stack up; others stopped — see logs/e1_micro_compose_ps.txt)
- Port: 5021 | Stages: 10,50,100,200 | Hold: 120s | Warmup: 20s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_micro_run3.log
- CSV: benchmark/results/e1-micro_run3-levels.csv

### E4 Durability — event (2026-12-05T16:18:08.654Z to 2026-12-05T16:20:16.187Z)
- Trials: 20 kill-after-200 | Acknowledged (HTTP 200): 20 | Persisted in DB: 20 | **Lost: 0**
- Killed container: event-app | Checked: mongo-event/fitness_event/fitnessdatas
- CSV: benchmark/results/e4_durability-event.csv

### E4 Durability — modular (2026-12-05T16:20:39.476Z to 2026-12-05T16:22:44.304Z)
- Trials: 20 kill-after-200 | Acknowledged (HTTP 200): 20 | Persisted in DB: 20 | **Lost: 0**
- Killed container: modular-app | Checked: mongo-modular/fitness_modular/telemetry_fitness_data
- CSV: benchmark/results/e4_durability-modular.csv

### E4 Durability — micro (2026-12-05T16:36:29.418Z to 2026-12-05T16:41:59.872Z)
- Trials: 20 kill-after-200 | Acknowledged (HTTP 200): 20 | Persisted in DB: 20 | **Lost: 0**
- Killed container: telemetry-service | Checked: mongo-micro/fitness_telemetry/fitnessdatas
- CSV: benchmark/results/e4_durability-micro.csv

### E3 Fault Isolation — event (2026-12-05T16:50:12Z → 2026-12-05T16:56:27Z)
- Baseline journeys: ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | p95=0.142s
- **Fault A** (notification path): during → ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | loadgen: logs/e3_event_faultA.log | recovery: TIMEOUTs
- **Fault B** (kill event-app): during → ingest=FAIL(000000) dashboard=FAIL(000000) goal_save=FAIL(000000) notification_write=FAIL(000000) | loadgen: logs/e3_event_faultB.log | recovery: TIMEOUTs
- Grafana annotations tagged `e3-fault` mark fault start/end.

### E3 Fault Isolation — modular (2026-12-05T16:58:12Z → 2026-12-05T17:04:20Z)
- Baseline journeys: ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | p95=0.1s
- **Fault A** (notification path): during → ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | loadgen: logs/e3_modular_faultA.log | recovery: TIMEOUTs
- **Fault B** (kill modular-app): during → ingest=FAIL(000000) dashboard=FAIL(000000) goal_save=FAIL(000000) notification_write=FAIL(000000) | loadgen: logs/e3_modular_faultB.log | recovery: TIMEOUTs
- Grafana annotations tagged `e3-fault` mark fault start/end.

### E3 Fault Isolation — micro (2026-12-05T17:06:40Z → 2026-12-05T17:13:10Z)
- Baseline journeys: ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | p95=NA
- **Fault A** (notification path): during → ingest=FAIL(000000) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(502) | loadgen: logs/e3_micro_faultA.log | recovery: TIMEOUTs
- **Fault B** (kill goal-service): during → ingest=OK(200) dashboard=FAIL(500) goal_save=FAIL(000000) notification_write=FAIL(500) | loadgen: logs/e3_micro_faultB.log | recovery: TIMEOUTs
- Grafana annotations tagged `e3-fault` mark fault start/end.

### E8 Burst clean re-run (2026-12-06T11:14:48Z to 2026-12-06T11:19:10Z)
- 0→200 clients in 5s (BURST=1), one variant at a time, DBs reset, GOAL_CPU_MS=10
- Logs: benchmark/results/logs/e8_{event,modular,micro}_burst.log
- CSVs: benchmark/results/e8_burst-*-burst-levels.csv

### E3 Fault Isolation FIXED — event (11:25:03Z)
- Baseline: ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=OK(201)
- Fault A (FAULT_NOTIFICATIONS=1): during → ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | recovery 0s | log e3_event_faultA.log
- Fault B (kill event-app): during → ingest=FAIL(000000) dashboard=FAIL(000000) goal_save=FAIL(000000) notification_write=FAIL(000000) | recovery 0s | log e3_event_faultB.log
- Probe uses type=GOAL_REACHED (enum-valid) — prior runs used invalid type=TEST

### E3 Fault Isolation FIXED — modular (11:29:55Z)
- Baseline: ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=OK(201)
- Fault A (FAULT_NOTIFICATIONS=1): during → ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(500) | recovery 0s | log e3_modular_faultA.log
- Fault B (kill modular-app): during → ingest=FAIL(000000) dashboard=FAIL(000000) goal_save=FAIL(000000) notification_write=FAIL(000000) | recovery 1s | log e3_modular_faultB.log
- Probe uses type=GOAL_REACHED (enum-valid) — prior runs used invalid type=TEST

### E3 Fault Isolation FIXED — micro CLEAN re-run (11:45:35Z)
- Baseline: ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=OK(201) | loadgen 50u (micro known-broken at 100u per E1)
- Fault A (stop notification-service): during → ingest=OK(200) dashboard=OK(200) goal_save=OK(200) notification_write=FAIL(502) | recovery 12s | log e3_micro_faultA.log
- Fault B (kill goal-service): during → ingest=OK(200) dashboard=FAIL(500) goal_save=FAIL(000) notification_write=OK(201) | recovery 8s | log e3_micro_faultB.log
- Probe uses type=GOAL_REACHED; loadgen STEPS=50 (not 100) because micro collapses ≥100u (E1: 65% timeouts)

### E2 Scale-out (2026-12-06T11:47:01Z to 2026-12-06T12:06:56Z)
- Load: 100 users, hold 120s, warmup 20s
- **Micro**: baseline rep1 → e2_scale-micro_baseline_rep1-levels.csv; scale goal-service=2 → e2_scale-micro_goal_rep2-levels.csv (containers: 2)
- **Modular**: baseline → e2_scale-modular_baseline_rep1-levels.csv; rep2 → e2_scale-modular_rep2-levels.csv; rep3 → e2_scale-modular_rep3-levels.csv (nginx LB on :5011)
- **Event**: baseline → e2_scale-event_baseline_rep1-levels.csv; rep2 (in-process bus, expect lost notifications) → e2_scale-event_rep2-levels.csv
- Override: benchmark/scripts/e2-override.yml (!reset container_name/ports)
