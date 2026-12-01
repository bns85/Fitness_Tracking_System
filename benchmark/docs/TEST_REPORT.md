# PulseFlow — Independent Test Report

<!-- AUDIT PROGRESS: phases done: 1, 2-Event-Driven, 2-Modular, 2-Microservices, 3, 4, 5 next: none — audit complete -->

Auditor: independent tester (no memory of earlier work).
Method: only commands that were actually run are written below. Anything not run says NOT RUN and why.
Nothing in the application was modified. Created files only under `benchmark/docs/TEST_REPORT.md`,
`benchmark/audit/` and `benchmark/results/audit/`.

---

## Phase 1 — Repository and git

### 1.1 Git state (command: `git status -sb`, `git branch -a`, `git log --oneline -25`, `git stash list`, `git log origin/main..HEAD --oneline`)

| Item | Real output |
|---|---|
| Branch at start | `main`, tracking `origin/main`, **ahead 1** |
| Branch now | `audit/test-report` (created by the auditor for this report) |
| Unpushed commits | `bedba21 docs: add FINAL_REPORT.md with real benchmark data, 3 comparisons, ADR-006, 3 design patterns` (1 commit) |
| Stash list | empty (no output) |
| Local branches | `main`, `poorna/micro`, `siddharth/benchmark`, `sourabha/foundation`, `suhas/modular` |
| Remote branches | `origin/main`, `origin/poorna/micro`, `origin/suhas/modular` (`origin/HEAD -> origin/main`) |
| Merged into main | all 4 local branches are merged (`git branch --merged main` prints all of them) |
| Unmerged branches | none (`git branch --no-merged main` prints nothing) |
| Remote branches not merged | none (both remote branches are merged) |
| Tags | `day0-ready`, `hub-v1`, `modular-ready` — all three EXPECTED tags EXIST |

Note: `siddharth/benchmark` and `sourabha/foundation` exist only locally, but their content is already inside main
(all are listed by `git branch --merged main`).

### 1.2 Uncommitted files (command: `git status --porcelain`, `git diff --numstat`, `git diff --ignore-cr-at-eol`)

157 files show as ` M` (modified). **No untracked files, no staged files.**

Verification that these are NOT content changes:

```
$ git diff --ignore-cr-at-eol --stat | tail -5
(empty output)
$ git -c core.autocrlf=true diff --numstat | awk '$1!=$2' | wc -l
0
$ file Event_Driven/Event_Backend/src/server.js
... with CRLF line terminators
$ git show HEAD:Event_Driven/Event_Backend/src/server.js | file -
... UTF-8 text (LF)
```

Conclusion: all 157 "modifications" are **CRLF vs LF line endings only** (Windows checkout/editor saved the files
with Windows line endings; git stores LF). Insertions equal deletions in every file (19348 / 19348).
**No body of code was changed by these files.** They cannot be attributed to a person with certainty —
it is a Windows working-copy artefact. They were NOT committed by the auditor.

Groups affected (paths from `git status --porcelain`):
Event_Driven/Event_Backend/src (4 files), Frontend_Shared/compare.html, Microservices (60 files),
Modular_Monolith (28 files), benchmark (23 files), root `docker-compose.yml`, `docs/adr/ADR-002..005` (4 files).

### 1.3 Expected artefacts on this branch (command: `git ls-files`, `ls`)

| Artefact | Status |
|---|---|
| `Event_Driven/Event_Backend` | EXISTS |
| `Modular_Monolith/Modular_Backend` | EXISTS |
| `Microservices/` | EXISTS |
| `Frontend_Shared/` | EXISTS |
| `benchmark/contract/` | EXISTS (`contract.js`, `contract.test.js`, `API_CONTRACT.md`) |
| `benchmark/loadgen.js` + `benchmark/loadgen.selftest.js` | EXISTS (matches `benchmark/loadgen*`) |
| `benchmark/generate_dashboard.py` | EXISTS |
| Prometheus config | EXISTS (`benchmark/prometheus/prometheus.yml`) |
| Grafana config | EXISTS (`benchmark/grafana/provisioning/...`, `benchmark/grafana/dashboards/event-vs-polling.json`) |
| compose files | EXISTS: `docker-compose.yml`, `Microservices/docker-compose.micro.yml`, `Modular_Monolith/docker-compose.modular.yml`, `Modular_Monolith/docker-compose.modular-scale.yml`. **No per-style compose file for Event-Driven** (it only has a `Dockerfile`; it is defined in the root compose) |
| `docs/HYPOTHESES.md` | MISSING at `docs/` — the file lives at **`benchmark/docs/HYPOTHESES.md`** (EXISTS there) |
| `benchmark/analysis/check_panels.js` | EXISTS |

Nothing had to be looked up on another branch: every expected file is present on `main` / `audit/test-report`.

### 1.4 Safety checks (command: `git ls-files | grep -E "\.env$|node_modules|Dataset/"`)

| Check | Result |
|---|---|
| `.env` tracked | **none** (only `benchmark/results/ENVIRONMENT.md` matches the word "env") |
| `node_modules` tracked | **none** |
| `Dataset/` tracked | **YES — 29 CSV files are committed** (`Dataset/Dataset/mturkfitbit_export_*/...`). On disk `Dataset/` is **589 MB**; `.git` is **118 MB**. There is no root `.gitignore`. This is a repo-hygiene problem (Sourabha, root owner), not a secret leak |
| Secrets | `Event_Driven/Event_Backend/src/utils/seed.js:25` and `Polling/Polling_Backend/src/utils/seed.js:25` contain `password: "password123"` — a local dev seed credential only, no real secret found |
| Polling intact | **EXISTS and untouched**: 41 tracked files, folders `Polling/Polling_Backend` and `Polling/Polling_Frontend` present on disk, `git status --porcelain Polling/` empty (no modifications, no deletions) |
| Legacy results | `benchmark/results/legacy_polling/` EXISTS with `e1-run1..run5-levels.csv`, `logs/`, `screenshots/`, plus `_invalid_before_fix/`, `_invalid_demo/`, `_smoke/` subfolders |

### 1.5 Owners (from the team plan; used in the problem list later)

| Person | Scope |
|---|---|
| Sourabha | repo root, `Frontend_Shared`, Event-Driven, contract tests, integration |
| Suhas | Modular Monolith |
| Poorna | Microservices |
| Siddharth | benchmark (loadgen, Prometheus, Grafana, results) |

### Phase 1 verdict: PASS (with one hygiene warning)

- Current branch at start: `main` (ahead 1); unpushed commit `bedba21`.
- Uncommitted: 157 files, all CRLF-only, no content change.
- All expected folders/files EXIST on the branch.
- All three expected tags EXIST; all local branches merged.
- Warning: 29 Dataset CSV files (589 MB) are committed to git.

---

## Phase 2 — Event-Driven (port 5001)

Docker note: `docker` is NOT on PATH in this WSL distro (`The command 'docker' could not be found in this
WSL 2 distro`). The working binary is `docker.exe`. Every command below therefore used
`DOCKER=/mnt/c/Users/soura/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe`.
Docker Desktop was NOT running at the start of the audit; the auditor started it (no application file touched)
and waited until `docker info` returned `29.7.2`.

### 2.E1 Build and start

Exact command and real timing:

```
$ "$DOCKER" compose down                       # stop the stale auto-started containers (no -v)
$ start=$(date +%s); "$DOCKER" compose up -d --build; end=$(date +%s)
=== BUILD SECONDS: 14 ===
```

`up -d --build` printed `Image fitness_tracking_system-event-app Building` … `Built` (14 s total, image layers
mostly cached). Compose printed one warning:
`Found orphan containers (polling-app, redis-polling, mongo-polling) for this project` — the polling services
were removed from the compose file but their old containers still exist. **They were NOT removed** (legacy evidence).

`docker compose ps` (saved in `benchmark/results/audit/event-driven/compose-ps.txt`):

```
benchmark-grafana      Up About a minute   0.0.0.0:3000->3000/tcp
benchmark-prometheus   Up About a minute   0.0.0.0:9090->9090/tcp
event-app              Up About a minute (healthy)   0.0.0.0:5001->5001/tcp
mongo-event            Up About a minute (healthy)   127.0.0.1:27019->27017/tcp
redis-event            Up About a minute (healthy)   6379/tcp
```

`docker compose logs --tail=40 event-app` (`benchmark/results/audit/event-driven/logs-event-app.txt`):

```
event-app  | MongoDB connected: mongo-event
event-app  | 🚀 Server running on http://localhost:5001
event-app  | 📡 Test Dashboard: http://localhost:5001/api/dashboard/12345
event-app  | 📡 Ingest Steps: POST http://localhost:5001/api/telemetry/steps
event-app  | Redis connected
```

Real-DB check: `docker logs event-app | grep -inE "mock|in-memory|fallback"` → **no matches**. `MongoDB connected:
mongo-event` is the real host name from compose. **PASS — real Mongo and real Redis.**

### 2.E2 Endpoints

| Check | Command | Real output | Verdict |
|---|---|---|---|
| `/health` | `curl -s -w "%{http_code}" localhost:5001/health` | `{"status":"ok","timestamp":"2026-12-01T13:08:59.180Z"}` `HTTP 200` | PASS |
| `/api/meta` | `curl localhost:5001/api/meta` | `{"name":"PulseFlow","version":"1.0.0","style":"event-driven","variant":"event"}` `HTTP 200` | PASS (names the style) |
| `/metrics` | `curl localhost:5001/metrics` | `http_request_duration_seconds` present (38 lines); `db_operations_total` present. Immediately after start `db_operations_total` had 0 samples; after the behaviour flow it had 6 label sets, e.g. `db_operations_total{op="save",...} 71`, `...{op="find",...} 143` | PASS |
| Extra | — | `events_published_total` (STEP_UPDATED 20, GOAL_REACHED 11 …), `notification_listeners` present, labels `variant="event" service="app"` | PASS |

Saved: `benchmark/results/audit/event-driven/` (`compose-ps.txt`, `logs-event-app.txt`, `logs-dbs.txt`).

### 2.E3 Frontend

| File | `curl -o /dev/null -w "%{http_code}"` |
|---|---|
| `/` (index.html) | **200** (12822 bytes) |
| `/config.js` | 200 |
| `/app.js` | 200 |
| `/styles.css` | 200 |
| `/compare.html` | 200 |

Headless browser: Playwright is installed but cannot run — `npx playwright --version` →
`You are running Node.js 18.19.1. Playwright requires Node.js 20 or higher.` Google Chrome for Windows IS present,
so the auditor used `chrome.exe --headless=new --screenshot=…` (background, 20 s page budget).

Screenshot saved: **`benchmark/results/audit/event-driven/screenshot_index.png`**. It shows the real app:
sidebar (Overview / Activity / Goals / Workout / Insights), badge `ARCHITECTURE: EVENT-DRIVEN`, user `1503960366`,
`DAILY STEPS 64 / 10,000`, `STEPS 64`, `ACTIVE CALORIES 14`, `DISTANCE 0.00 km`, `Workout session — No active session`.
No error overlay visible.

**Console errors: NOT CAPTURED.** Chrome was driven from WSL without the DevTools protocol, so JS console output was
not readable. Manual steps for the human are in section 3 of this report.

### 2.E4 Behaviour flow (new userId every time)

Script written by the auditor: `benchmark/audit/behaviour_flow.sh`.
Full output: `benchmark/results/audit/event-driven/behaviour_flow.txt`.
User: `audit-event-1796130869-20518`.

| # | Step | Real result | Verdict |
|---|---|---|---|
| 1 | dashboard before | `HTTP 200`, `latestActivity: null`, `goals: []` | PASS |
| 2 | create **daily** goal (steps 5000) | `HTTP 200`, `success:true`, raw goal doc with `_id`, `period:"daily"` | PASS |
| 3 | create **weekly** goal (steps 20000) | `HTTP 200`, `period:"weekly"` | PASS |
| 4 | list goals | `HTTP 200`, 2 goal **views** with `goalId/percentage/remaining/status` | PASS |
| 5 | open SSE `GET /api/notifications/:userId/stream` | connected | PASS |
| 6 | 3 × POST steps 2000 | `HTTP 200` each, `"Event STEP_UPDATED … published to Event Bus"` | PASS |
| 7 | SSE content | `event: notification` + `{"type":"GOAL_REACHED","title":"🎉 Daily Steps Goal Achieved!", …}` — **GOAL_REACHED count = 1** | **PASS** |
| 8 | list notifications | `HTTP 200`, 1 GOAL_REACHED | PASS |
| 9/10 | unread-count 1 → mark read → unread-count 0 | `HTTP 200` both | PASS |
| 11 | dashboard after steps, read twice | first `source:"database"` total **6000**; 2 s later `source:"cache"` total **6000** — cache key invalidated correctly | **PASS** |
| 12 | workout start | `HTTP 201`, `status:"in-progress"` | PASS |
| 13 | live metrics ×2 | `HTTP 200`, calories 20→40, steps 300→600 | PASS |
| 14 | workout active | `HTTP 200` | PASS |
| 15 | workout stop | `HTTP 200`, `workoutSummary.status:"completed"`, **recommendations: ["Optimal aerobic fat-burn zone maintained! …"]**, `inAppNotification WORKOUT_COMPLETED` | **PASS (result stored)** |
| 16 | workout history | `HTTP 200`, count 1, status `completed` with recommendations | PASS |
| 17 | dashboard after workout | steps **6000 → 6600**, calories 30 → 70, workout appears in `recentWorkouts` | PASS |
| 18 | bad body | POST steps without userId → **400** `{"success":false,"message":"userId and steps are required"}`; POST goal without target → **400** with `errors[]` | PASS |
| 19 | unknown route | `/api/does-not-exist` → **404**, `/nope` → **404** (Express HTML body) | PASS |
| 20 | meta | `HTTP 200`, `style:"event-driven"` | PASS |

### 2.E5 Contract tests

| Test file | Command | Result |
|---|---|---|
| `benchmark/contract/contract.js` | `BASE_URL=http://localhost:5001/api node benchmark/contract/contract.js` | **13/14 passed, 1 failed** (exit code printed 0) |
| `benchmark/contract/contract.test.js` | `BASE_URL=http://localhost:5001/api node --test benchmark/contract/contract.test.js` | **16 passed, 2 failed, 0 skipped** |

First failure message (`contract.js`):

```
✗ FAIL | 4.1 Dashboard totals reflect ingested steps (>= 1500) (steps=0)
Result for http://localhost:5001/api: 13/14 checks passed (FAILURES DETECTED)
```

Failures in `contract.test.js` (saved in `benchmark/results/audit/event-driven/contract_test.txt`):

```
not ok 7 - 2.5 GET /api/goals/:userId returns goal view models
    error: 'Created goal must be present in goals list'
not ok 13 - 4.1 GET /api/dashboard/:userId reflects ingested telemetry totals
    error: 'Dashboard steps should reflect at least 1500, got undefined'
```

Root cause found (the APP is right, the TESTS are wrong):
* test 2.5 looks for `g._id || g.id`, but goal **views** expose `goalId` — exactly what `API_CONTRACT.md` §3.2 documents;
* test 4.1 reads `data.totalSteps` / `data.activity.totalSteps`, but the dashboard returns
  `data.latestActivity.steps` — exactly what `API_CONTRACT.md` §3.4 documents.
Both test files (`contract.js:131`, `contract.test.js:302`) use the wrong field path. Reproduced twice in a row
(4.1 failed on both runs), so it is deterministic, not a race.

### 2.E6 Unit / integration tests of the style

| Command (in `Event_Driven/Event_Backend`) | Result | Exit code |
|---|---|---|
| `npm test` | Story 1 `5/5`, Story 2 `6/6`, Story 3 `6/7` → **Overall 17 / 18** | **1** |
| `npm run test:goals` (`tests/testGoalFeature.js`) | **24 / 24 PASSED** | 0 |
| `npm run test:integration` (`tests/testIntegrationSensorEventNotification.js`) | **6 / 6 PASSED** | 0 |

The single failure (`benchmark/results/audit/event-driven/npm_test.txt`):

```
[STEP 5] Event Bus: WORKOUT_STARTED -> WORKOUT_COMPLETED -> RECOMMENDATION_GENERATED
✘ FAIL: Missing events: {"workoutStarted":false,"workoutCompleted":false,"recommendationGenerated":false,"notificationCreated":false}
```

Root cause: the log line above it says `[INFO] Backend server already running on port 5001.`.
`tests/testWorkoutFlow.js:97` detects the **container** on 5001 and reuses it for the HTTP calls, but it then
subscribes to its own in-process `eventBus` (`tests/testWorkoutFlow.js:153-162`). Events fired inside the
container can never reach the test process, so STEP 5 can never pass while the stack is up.
**Not an application bug — a test-harness limitation.** It would pass only with no server on 5001 and a DB the
test can reach (the fallback default is `mongodb://localhost:27017/fitness_tracker`, i.e. the silent mock path).

### 2.E7 Event-Driven specific checks

| Check | Evidence | Verdict |
|---|---|---|
| Ingest answers **before** saving | `src/routes/telemetry.js` publishes `STEP_UPDATED` then `res.json(...)` with no await of any DB write. Measured: `POST /api/telemetry/steps` answered in **20 ms**; the dashboard read immediately after already showed 500 steps (the async consumer had finished by then, ~30 ms later). So the answer never waits for the save. | PASS |
| `GOAL_CPU_MS` exists, default 0 | `src/utils/goalProgress.js:126` → `Number(process.env.GOAL_CPU_MS \|\| 0)`; compose sets `GOAL_CPU_MS: "10"` | PASS |
| Dashboard cache key consistent | controller caches `dashboard:${userId}` (`dashboardController.js:13`); consumer deletes **both** `dashboard:${userId}:${date}` and `dashboard:${userId}` (`goalConsumer.js:41-43` and again after goal evaluation). Live test: read (0 steps) → 3 × 2000 steps → read again = **6000** within 2 s, `source:"database"` (cache was invalidated), then `source:"cache"` with the same 6000 | PASS — the old inconsistency is fixed |
| Workout stop stores the result | `workoutController.js:217-225` sets `status:"completed"` and `await workout.save()` **before** responding; `GET /workout/history` returned the completed workout with 2 persisted recommendations | PASS — fixed |

### 2.E8 Idle resource use (command: `docker stats --no-stream`, saved in `docker_stats.txt`)

```
event-app           8.55%   43.07MiB / 7.614GiB   0.55%
mongo-event        29.44%  181.1MiB / 7.614GiB   2.32%
redis-event         1.72%    3.555MiB / 7.614GiB  0.05%
benchmark-grafana   0.07%   67.63MiB / 7.614GiB   0.87%
benchmark-prometheus 0.76%  31.7MiB / 7.614GiB    0.41%
```

Mongo CPU is high (29 %) because the audit's own test traffic was still being written; treat as "idle after test traffic".

### Phase 2 verdict — Event-Driven: **PASS** (2 test-code defects, 0 application defects found)

---

## Phase 2 — Modular Monolith (port 5011)

### 2.M1 Build and start

Documented command in the repo (`benchmark/docs/TASK_SPEC.md`, T7):
`docker compose --profile modular up -d`.

**What that command really starts** (`docker compose --profile modular config --services`):

```
mongo-modular prometheus redis-event redis-modular mongo-event event-app grafana modular-app
```

The event services (`mongo-event`, `redis-event`, `event-app`) have **no `profiles:` key** in
`docker-compose.yml`, so `--profile modular` (and `--profile micro`) also starts the Event-Driven stack.
`docker compose config --profiles` prints only `micro modular` — the profile `event` mentioned in the
compose header comment ("Profiles: event, modular, micro, polling") **does not exist**.
To obey the "one variant at a time" rule the auditor started the modular services explicitly:

```
$ start=$(date +%s); "$DOCKER" compose up -d --build mongo-modular redis-modular modular-app prometheus grafana
=== BUILD SECONDS: 23 ===
```

`docker compose ps`:

```
benchmark-grafana      Up    0.0.0.0:3000->3000/tcp
benchmark-prometheus   Up    0.0.0.0:9090->9090/tcp
modular-app            Up 27 seconds (healthy)  0.0.0.0:5011->5011/tcp
mongo-modular          Up (healthy)  127.0.0.1:27020->27017/tcp
redis-modular          Up (healthy)  6379/tcp
```

**Logs: `docker logs modular-app` returned ZERO lines** (`wc -l` = 0). Reason: with `QUIET=1` the app
guards its start-up lines — `server.js:103 if (!config.quiet)`, `config/db.js` wraps
`MongoDB connected: ...` in `if (!config.quiet)`, `config/redis.js:16 if (!config.quiet)`.
So the requested log line "MongoDB connected: <real host>" **cannot be seen for this style while QUIET=1**.

Real-DB proof obtained instead (stronger than a log line):

```
$ curl -X POST localhost:5011/api/goals {...target:1234...}   → HTTP 200
$ docker exec mongo-modular mongosh fitness_modular --eval "db.getCollectionNames()..."
workouts_data 0
goals_data 1
notifications_data 0
telemetry_fitness_data 0
```

The goal created through the API is inside `fitness_modular` on `mongo-modular`. `docker inspect modular-app`
shows `MONGO_URI=mongodb://mongo-modular:27017/fitness_modular`, `REDIS_URL=redis://redis-modular:6379`,
`GOAL_CPU_MS=10`, `FAULT_NOTIFICATIONS=0`, `QUIET=1`.
`docker logs modular-app | grep -iE "mock|in-memory|fallback"` → **no matches**.
**PASS — real Mongo and real Redis (verified in the database, not only in a log).**

### 2.M2 Endpoints

| Check | Real output | Verdict |
|---|---|---|
| `/health` | `{"status":"ok","timestamp":"2026-12-01T13:44:59.142Z"}` `HTTP 200` | PASS |
| `/api/meta` | `{"name":"PulseFlow","version":"1.0.0","style":"modular-monolith","variant":"modular"}` `HTTP 200` | PASS |
| `/metrics` | `http_request_duration_seconds` present (475 lines), `db_operations_total` present with 6 op labels (`save 34`, `find 41`, `findOne 33`, `aggregate 25`, `findOneAndUpdate 14`), labels `variant="modular" service="app"` | PASS |

### 2.M3 Frontend

`/`, `/config.js`, `/app.js`, `/compare.html`, `/styles.css` all **HTTP 200**.
Screenshot: **`benchmark/results/audit/modular/screenshot_index.png`**.
Console errors: NOT CAPTURED (same reason as Event-Driven — no DevTools protocol; manual steps in section 3).

### 2.M4 Behaviour flow (user `audit-modular-1796132871-29802`)

Output: `benchmark/results/audit/modular/behaviour_flow.txt`. Same 20 steps as Event-Driven:

| Step | Real result | Verdict |
|---|---|---|
| dashboard before | 200, `latestActivity:null` | PASS |
| daily goal 5000 / weekly goal 20000 | 200 / 200, raw goal docs | PASS |
| list goals | 200, 2 views with `goalId/percentage/status` | PASS |
| SSE `GET /api/notifications/:userId/stream` → `GOAL_REACHED` | `event: notification` + `{"type":"GOAL_REACHED","title":"Goal Reached!","message":"Congratulations! You reached your daily goal of 5000 steps!"…}` — **count = 1** | **PASS** |
| notifications list / unread 1→0 / mark read | 200 / 200 / 200 | PASS |
| dashboard after steps, read twice | 6000 within 2 s, first `source:"database"` then `source:"cache"` | PASS |
| workout start (201) → live-metrics ×2 (200) → stop (200) → history (200, completed, 1 recommendation) | as above; dashboard 6000 → **6600** steps, 30 → 70 calories | PASS |
| validation | 400 `{"success":false,"message":"userId and steps are required"}`; 400 `{"errors":["type is required","target is required"]}` | PASS |
| unknown route | 404 `/api/does-not-exist`, 404 `/nope` | PASS |
| `/api/meta` | 200 `style:"modular-monolith"` | PASS |

**Same JSON field names as Event-Driven for every step.** Differences are only in message text
(event: `"🎉 Daily Steps Goal Achieved!"` vs modular: `"Goal Reached!"`; ingest message
`"Event STEP_UPDATED … published to Event Bus"` vs `"Telemetry recorded successfully"`).

### 2.M5 Contract tests

| Test file | Result |
|---|---|
| `contract.js` | **13/14** — only `✗ FAIL 4.1 Dashboard totals … (steps=0)` |
| `contract.test.js` | **16 pass / 2 fail** — same two failures as Event-Driven (`2.5 … Created goal must be present`, `4.1 … got undefined`) |

Identical to Event-Driven → confirms the failures are in the **tests**, not in this style.

### 2.M6 Tests of the style + module checker

| Command (in `Modular_Monolith/Modular_Backend`) | Result | Exit |
|---|---|---|
| `npm test` (runs `checkModules.test`, `server.test`, `modularIntegration.test`, `notificationHub.test` **then** `scripts/check-modules.js`) | `# tests 28 / # pass 28 / # fail 0` + `✅ All module boundaries are valid.` | **0** |
| `node scripts/check-modules.js` | `✅ All module boundaries are valid. No violations found.` | 0 |

**Checker proven able to fail** (temporary copy in `/tmp/opencode/modules_broken`, repo untouched):

```
$ printf 'require("../notifications/models/Notification");' >> /tmp/opencode/modules_broken/goals/index.js
$ node Modular_Monolith/Modular_Backend/scripts/check-modules.js /tmp/opencode/modules_broken
❌ MODULE BOUNDARY VIOLATIONS DETECTED:
  • index.js:336 in module 'goals'
    Import: ../notifications/models/Notification
    Violation: Module 'goals' illegally imports internal file of module 'notifications'…
    Violation: Module 'goals' illegally imports model directly from module 'notifications'…
EXIT=1
$ node …/check-modules.js          # real code, unchanged
✅ All module boundaries are valid.   EXIT=0
```

`git status --porcelain Modular_Monolith` still shows only the pre-existing CRLF diff — **the repo was not modified.**

### 2.M7 Modular-specific checks

| Check | Evidence | Verdict |
|---|---|---|
| Modules import each other only through `index.js` | `check-modules.js` PASS on real code, FAIL (exit 1) on a broken copy | PASS |
| Each module uses its own collections | `fitness_modular` has exactly `goals_data`, `notifications_data`, `telemetry_fitness_data`, `workouts_data` | PASS |
| Notification hub adapter (in-memory **and** Redis) | `src/notifications/NotificationHub.js` defines `InMemoryHub`, `RedisHub`, factory `createNotificationHub()` which picks Redis when `REDIS_URL`/`REDIS_HOST` is set (it is, in compose → RedisHub active). Unit tests cover `NotificationHub - InMemoryHub`, `NotificationHub - RedisHub`, `createNotificationHub factory` | PASS |
| Steps saved **before** the answer | `POST /api/telemetry/steps` answered `HTTP 200 in 38 ms`; the dashboard read issued immediately after already showed `steps=700`. No async gap visible → write completes before/with the response | PASS |
| `GOAL_CPU_MS` works if present | `docker inspect`: `GOAL_CPU_MS=10`; `src/config/index.js` reads it; compose sets `GOAL_CPU_MS: "10"` | PASS (present and wired) |
| `FAULT_NOTIFICATIONS` works if present | `src/config/index.js:24 faultNotifications: process.env.FAULT_NOTIFICATIONS === "1"`; `src/modules/notifications/index.js:21-23` throws `Simulated fault: FAULT_NOTIFICATIONS=1 triggered`. Runtime value is `"0"` → **not exercised at runtime** (would need a compose env change, which the auditor does not do). Unit-level only. | PARTIAL — code exists, not runtime-tested |

### 2.M8 Idle resources and Prometheus (`docker stats --no-stream`)

```
modular-app          0.99%  35.13MiB / 512MiB    6.86%   ← 512 MB limit, as documented in ENVIRONMENT.md
mongo-modular        0.65%  80.54MiB / 7.614GiB  1.03%
redis-modular        0.89%  3.598MiB / 7.614GiB  0.05%
benchmark-grafana    0.08%  66.51MiB / 7.614GiB  0.85%
benchmark-prometheus 0.20%  25.58MiB / 7.614GiB  0.33%
```

Prometheus targets while modular runs (`benchmark/results/audit/modular/prometheus_targets.txt`):
`modular-app | modular-app:5011 | variant=modular | up`; `event-app … down`; `microservices … down`;
`polling-app … down`; `cadvisor … down`; `csv-results … up` (exporter still running); `loadgen … down`.

### Phase 2 verdict — Modular Monolith: **PARTIAL**

Everything functional **passed** (28/28 unit+integration, checker PASS and able to fail, full behaviour flow,
contract 13/14 & 16/18 with the same two *test* bugs). It is "PARTIAL" only because:
(a) `docker logs modular-app` is empty with `QUIET=1`, so the required log-based real-Mongo proof is not
available (proved via the DB instead), and (b) `FAULT_NOTIFICATIONS` could not be exercised at runtime.

---

## Phase 2 — Microservices (gateway port 5021)

Docker note (same as Phase 2 Event-Driven): `docker` is not on PATH in this WSL distro, so every command used
`DOCKER=/mnt/c/Users/soura/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe`.

### 2.S1 Build and start

**Command actually used**

```
$ "$DOCKER" compose --profile micro up -d --wait \
    gateway telemetry-service goal-service notification-service workout-service
```

The explicit service list is deliberate. `"$DOCKER" compose --profile event config --services` returns
`redis-event mongo-event event-app prometheus grafana` — the Event-Driven services have **no** `profiles:` key in
the root `docker-compose.yml`, so `--profile micro` (or `--profile modular`) silently starts them too. Starting one
style at a time therefore required naming the services.

Evidence: `benchmark/results/audit/micro/up-build.log` (449 lines, ends `Container gateway Started`),
`benchmark/results/audit/micro/compose-ps.txt`.

Result: all five micro containers **healthy**; `prometheus` and `grafana` already up.
`compose-ps.txt` shows only `gateway` publishes a host port (`0.0.0.0:5021->5021/tcp`); `telemetry-service`,
`goal-service`, `notification-service`, `workout-service` show `5022/tcp`, `5023/tcp`, `5024/tcp`, `5025/tcp`
with **no host binding** — confirmed from the host: `curl localhost:5022..5025/health` returns `000`.

### 2.S2 Endpoints

| Check | Real output | Verdict |
|---|---|---|
| `GET :5021/health` | `200` | PASS |
| `GET :5021/api/meta` | `{"name":"PulseFlow","version":"1.0.0","style":"microservices","variant":"micro"}` `HTTP:200` | PASS |
| Internal `/health` on 5022–5025 | reached through the gateway's Docker network (not published to host) — `notification-service` and `workout-service` return `200` inside the network | PASS |
| `X-Request-Id` echoed | `GET /health` → `X-Request-Id: echo-test-99`; `POST /api/telemetry/steps` → `x-request-id: echo-test-99` | PASS |

### 2.S3 Frontend

`http://localhost:5021/`, `/config.js`, `/app.js`, `/compare.html`, `/styles.css` → all `200`.
Screenshot: `benchmark/results/audit/micro/screenshot_index.png` (102 504 bytes — non-blank, rendered by headless
Windows Chrome).
Browser console errors: **NOT RUN** — no DevTools protocol is reachable from WSL for a headless Chrome screenshot;
manual check in a real browser is required.

### 2.S4 Behaviour flow (20/20 steps)

File: `benchmark/results/audit/micro/behaviour_flow.txt` (89 lines, 20 `##########` sections, user
`audit-micro-1796133497-16615`).

| Steps | Result |
|---|---|
| 1–4 dashboard before, daily goal, weekly goal, list goals | all `HTTP:200`, goals created with `goalId` |
| 5–7 SSE stream + ingest 3×2000 steps | SSE file contains `event: notification` / `data: {... "type":"GOAL_REACHED" ...}` — `GOAL_REACHED present? 1` |
| 8–10 list / unread 1 → mark read → unread 0 | `unreadCount` 1 then 0 |
| 11 dashboard read twice | first `"source":"database"`, second `"source":"cache"` (cache invalidation works through the gateway) |
| 12–16 workout start / live ×2 / active / stop / history | start `HTTP:201`, stop stores `caloriesBurned:40` and `recommendations:["Optimal aerobic fat-burn zone maintained!..."]`, history returns the stored workout |
| 17 dashboard after workout | `recentWorkouts[0].recommendations` present, daily goal `achieved:true` |
| 18 validation | bad step body → `400 "userId and steps are required"`; bad goal body → `400` with `errors[]` |
| 19 unknown routes | `/api/does-not-exist` → `404`, `/nope` → `404` |
| 20 meta | `style:microservices`, `variant:micro`, `HTTP:200` |

### 2.S5 Contract tests

`benchmark/results/audit/micro/contract_js.txt` → **13/14**, the single failure being
`4.1 Dashboard totals reflect ingested steps (>= 1500) (steps=0)`.
`benchmark/results/audit/micro/contract_test.txt` → `# tests 18 / # pass 16 / # fail 2`.

**This is identical to the other two styles** — `grep '✗' benchmark/results/audit/{event-driven,modular}/contract_js.txt`
shows the same single `4.1` failure and the same `13/14` on Event-Driven and Modular. So the two failures are
*test-side*, not style-side (same root cause already described in Phases 2-Event/2-Modular).

### 2.S6 Unit tests of the style — **NOT RUN (dependencies missing)**

```
gateway              npm ERR! Missing script: "test"        (package.json has only "start")
goal-service         # tests 5  # pass 4  # fail 1   REAL_EXIT=1
notification-service # tests 2  # pass 0  # fail 2   REAL_EXIT=1
telemetry-service    # tests 2  # pass 2  # fail 0   REAL_EXIT=0
workout-service      # tests 1  # pass 0  # fail 1   REAL_EXIT=1
```

Root cause found — **the tests never started**, they died on missing modules:

```
goal-service        Error: Cannot find module 'prom-client'
notification-service Error: Cannot find module 'ioredis'  /  Cannot find module 'mongoose'
workout-service     Error: Cannot find module 'ioredis'
```

```
$ for d in Microservices/*/; do [ -d "$d/node_modules" ] && echo EXISTS || echo MISSING; done
Microservices/gateway/ ... MISSING   (all 7 directories)
$ [ -d Event_Driven/Event_Backend/node_modules ] && echo EXISTS   → EXISTS (124 entries)
$ [ -d Modular_Monolith/Modular_Backend/node_modules ] && echo EXISTS → EXISTS (97 entries)
```

`Microservices/.gitignore` does contain `node_modules/` and `**/node_modules/`, so nothing is committed — the
host simply never had `npm install` run for the microservices. The auditor did **not** run `npm install`, because
that would write files outside the three paths allowed for this audit.

### 2.S7 Microservices-specific checks

| Check | Evidence | Verdict |
|---|---|---|
| Database per service | `mongo-micro` holds exactly `fitness_telemetry` (405 504 B), `fitness_goals` (348 160 B), `fitness_notifications` (270 336 B), `fitness_workouts` (184 320 B) (+ admin/config/local) | PASS |
| No cross-service DB reads | `grep -rn` over `Microservices/*/` shows each service only ever references its own `*_URI`/collection | PASS |
| Same `X-Request-Id` across a journey | one request id `audit-fulljourney-1`: `telemetry-service` logged `ingest_received` → `data_saved` → `goal_evaluated`; `goal-service` logged `goal_evaluated` ×2; `notification-service` logged `notification_created` — all with `requestId:"audit-fulljourney-1"` | PASS |
| Journey log from the gateway | `gateway: 0 lines` for that request id — **the gateway emits no journey log lines** (only `X-Request-Id` echo) | PARTIAL |
| `sse_sent` step | never observed in any service log during the audit | NOT SEEN |
| Timeout + retry exist | `Microservices/shared/httpClient.js:76-84`: `DOWNSTREAM_TIMEOUT_MS` (default `1000`), `DOWNSTREAM_RETRIES` (default `1`, i.e. up to 2 attempts), `if (error.statusCode < 500) throw error` → 4xx are **not** retried | PASS |
| `downstream_call_duration_seconds` (AGREEMENTS.md) | defined at `Microservices/shared/metrics.js:30` | code only — **not observable at runtime**, because the micro Prometheus targets are down (below) |
| CPU limits = plan | `docker inspect`: gateway `100000000` (0.10), telemetry `250000000` (0.25), goal `350000000` (0.35), notification `200000000` (0.20), workout `100000000` (0.10) → **sum exactly 1.00** | PASS |
| Memory limits | gateway `268435456` = **256 MB**; the other four `536870912` = 512 MB. `benchmark/results/ENVIRONMENT.md` says "512 MB **per container**" | FAIL (doc vs reality, gateway) |
| Idle resources | `docker_stats.txt`: gateway 0.94 % / 25.45 MiB of 256 MiB, telemetry 13.67 % / 41.76 MiB, goal 1.26 % / 41.36 MiB, notification 1.36 % / 40.18 MiB, workout 1.17 % / 40.02 MiB, `mongo-micro` 81.65 MiB, `redis-micro` 3.609 MiB | captured |
| Prometheus targets | all five `microservices` targets **down** | FAIL (see below) |

**Prometheus micro targets are permanently unreachable.** `benchmark/prometheus/prometheus.yml` scrapes
`micro-gateway:5021`, `micro-telemetry:5022`, `micro-goal:5023`, `micro-notification:5024`, `micro-workout:5025`.
Those names exist in **neither** compose file (root compose services are `gateway`, `telemetry-service`,
`goal-service`, `notification-service`, `workout-service`; `Microservices/docker-compose.micro.yml` uses the same
names and no `micro-*` alias). Real DNS checks:

```
$ "$DOCKER" exec benchmark-prometheus nslookup micro-gateway
*** Can't find micro-gateway: No answer
$ "$DOCKER" exec telemetry-service node -e "require('dns').lookup(...)"
gateway        172.19.0.13          ← resolves
micro-gateway  EAI_AGAIN             ← does not
```

`benchmark/results/audit/micro/prometheus_targets_during_load.txt` (captured **while a load run was in progress**)
shows `microservices | micro-* | down` for all five, while `loadgen | host.docker.internal:9100 | up` and
`csv-results | host.docker.internal:9101 | up`.

#### Fault isolation test (notification-service stopped)

`benchmark/results/audit/micro/fault_test.txt`:

| Moment | Journey | HTTP |
|---|---|---|
| baseline | goal save / dashboard read / ingest | 200 / 200 / 200 |
| `compose stop notification-service` | stop took **1 338 ms** | — |
| while DOWN | ingest steps | **200** |
| while DOWN | dashboard read | **200** |
| while DOWN | goal save | **200** |
| while DOWN | workout start | **201** |
| while DOWN | gateway `/health` | **200** |
| while DOWN | notifications list | **502** (the one journey that depends on the stopped service) |
| `compose start notification-service` | healthy after **13 782 ms** | — |
| after recovery | ingest 200, notifications list **200** | — |

So 4 of 5 measured journeys survived; only the notification read degraded, and it recovered on its own.
This is the micro half of H3 — the monolith half was never run by the team (their own `FINAL_REPORT` §10 admits it).

#### Scale test (`--scale goal-service=2`)

1. **Root compose — FAILS.**
   ```
   $ "$DOCKER" compose --profile micro up -d --scale goal-service=2
   WARNING: The "goal-service" service is using the custom container name "goal-service".
            Docker requires each container to have a unique name. Remove the custom name to scale the service
   ```
   Still exactly 1 `goal-service` container.

2. **The documented command (Micro README) — creates both replicas but the stack does not come up.**
   ```
   $ "$DOCKER" compose -f Microservices/docker-compose.micro.yml --profile micro up -d --wait --scale goal-service=2
   Container microservices-goal-service-1 Started
   Container microservices-goal-service-2 Started
   dependency failed to start: container microservices-workout-service-1 is unhealthy
   EXIT=0   (took 122 s)
   ```
   `microservices-gateway-1` stayed in state `Created`.

   Root cause measured: that compose file's healthcheck is
   `node -e "fetch('http://127.0.0.1:5025/health')..."` with `timeout: 3s`, while `cpus: 0.10` is applied.
   Inside the container:
   ```
   $ time "$DOCKER" exec microservices-workout-service-1 node -e "console.log('booted')"
   real 0m2.510s
   $ ... fetch(...) → fetch ms 2496 ; real 0m8.095s
   ```
   and `docker inspect` shows `"Health check exceeded timeout (3s)"` ×31, `FailingStreak=31`, while a manual
   `fetch` returns `200` in ~2 s — **the service is fine, the healthcheck is not.**
   The *root* compose file uses `wget -qO-` with `timeout: 5s` for the same service, and `workout-service`
   is `healthy` there. Owner: Poorna.

3. **After forcing the gateway up** (`docker start microservices-gateway-1`), the scaling itself works:
   10 `POST /api/goals` with ids `scale-test-1..10` → **10/10 HTTP 200**, split
   `microservices-goal-service-1`: 4 (scale-test-2,3,9,10), `microservices-goal-service-2`: 6 (1,4,5,6,7,8).
   Teardown used `compose -f Microservices/docker-compose.micro.yml --profile micro down` (**no `-v`**) and the
   root micro stack was restarted with `--wait`.

### 2.S8 Prometheus / targets while micro runs

`benchmark/results/audit/micro/prometheus_targets.txt` and `..._during_load.txt`:

| job | instance | health |
|---|---|---|
| `microservices` | `micro-gateway:5021` … `micro-workout:5025` (5 targets) | **down** (all five) |
| `csv-results` | `host.docker.internal:9101` | up |
| `loadgen` | `host.docker.internal:9100` | up only while a loadgen run is active, otherwise down |
| `event-app`, `modular-app`, `polling-app` | — | down (not running) |
| `cadvisor` | `cadvisor:8080` | down (no cAdvisor on Docker Desktop) |

### Phase 2 verdict — Microservices: **PARTIAL**

Functional behaviour is as good as the other two styles: 20/20 behaviour steps, contract 13/14 and 16/18 with the
same two *test* defects, database-per-service proven, `X-Request-Id` correlation proven across three services,
CPU limits exactly matching the plan, and a clean fault-isolation result (4/5 journeys survive, 13.8 s recovery).
It is PARTIAL because:

(a) **no unit test could actually run** — `node_modules` is missing for all seven `Microservices/*` directories
and `gateway` has no `test` script at all;
(b) **all five Prometheus micro targets are dead** because `prometheus.yml` uses hostnames that do not exist;
(c) the gateway writes **no journey log lines**, so an E7-style journey rebuild cannot start at the entry point;
(d) the documented `--scale` command **cannot complete** on `Microservices/docker-compose.micro.yml` because of
the 3 s / `node -e` healthcheck under a 0.10 CPU limit;
(e) `gateway` has a 256 MB limit while `ENVIRONMENT.md` documents 512 MB for every container.

---

## Phase 3 — Load generator, runs, observability

### 3.1 Load generator self-test

`node benchmark/loadgen.selftest.js` → **PASS 6/6**, saved at `benchmark/results/audit/loadgen_selftest.txt`.
Version string reported by every run: `v3-three-variant`. Metrics port used for the audit runs: `9100`
(self-test uses `9199`).

### 3.2 Auditor's smoke runs (same profile for all three styles)

Command shape (one variant at a time, `docker compose ... down`-style `stop` between variants):

```
VARIANT=<event|modular|micro> EXP=smoke RUN_LABEL=<x>1 OUT_DIR=benchmark/results/audit \
USERS=10 HOLD_S=30 WARMUP_S=10 METRICS_PORT=9100 node benchmark/loadgen.js
```

Files: `benchmark/results/audit/smoke-event1-levels.csv`, `smoke-modular1-levels.csv`, `smoke-micro1-levels.csv`
(+ `smoke-*.log`). Note `smoke-event1-levels.csv` has 5 data rows: the first is an earlier 10-user-only smoke.

| users | event delivered / timeouts / p50 / p95 | modular delivered / timeouts / p50 / p95 | micro delivered / timeouts / p50 / p95 |
|---:|---|---|---|
| 10 | 18 / 0 / 0.048 s / 0.216 s | 21 / 0 / 0.041 s / 0.054 s | 19 / 0 / 0.128 s / 0.427 s |
| 50 | 102 / 0 / 0.046 s / 0.134 s | 99 / 0 / 0.041 s / 0.115 s | 80 / **15** / 1.841 s / 2.991 s |
| 100 | 192 / 0 / 0.044 s / 0.208 s | 197 / 0 / 0.044 s / 0.097 s | 60 / **56** / 7.569 s / 7.986 s |
| 200 | 413 / 0 / 0.075 s / 0.264 s | 407 / 0 / 0.077 s / 0.239 s | 9 / **308** / 1.499 s / 2.053 s (252 ingest errors) |

Reading: event and modular are indistinguishable at this (short) profile — **0 timeouts everywhere**; micro starts
timing out at 50 users and effectively collapses at 200.

**Repeat probe of micro at 100 users only** (`STEPS=100`, `benchmark/results/audit/smoke-micro100probe.log`):
`delivered=0  timeouts=109`, i.e. a *worse* result than the first micro run at the same load — the outcome is not
stable run-to-run. `benchmark/results/audit/micro/stats_during_load100.csv` (12 samples, 5 s apart) during that
probe:

| container | mean CPU | cgroup `nr_throttled` / `nr_periods` | throttled_usec |
|---|---:|---:|---:|
| gateway | 7.51 % (limit 10 %) | 757 / 1677 | 128 362 886 |
| telemetry-service | 20.73 % (limit 25 %) | 839 / 1994 | 112 233 086 |
| goal-service | 24.45 % (limit 35 %) | 691 / 2004 | 84 843 118 |
| notification-service | 2.94 % (limit 20 %) | 248 / 2011 | 27 956 093 |
| workout-service | 3.13 % (limit 10 %) | 530 / 2022 | 78 175 927 |

Every microservice is spending 12–45 % of its cgroup periods **throttled**, and `gateway` (0.10 CPU, on the
critical path of every request) is the smallest slice — consistent with the collapse above.

### 3.3 Load generator runs used by the team

`benchmark/results/RUN_LOG.md` documents E1 (10/50/100/200, 120 s hold, 20 s warmup), E3 fault and E8 burst.
Every E1 entry appears **twice** (two time blocks, 09:58–11:27 and 12:07–13:05 on 2026-11-26) even though each
`e1-event_runN-levels.csv` contains only 4 rows (one run). The micro and modular CSVs contain **8** rows each
(see Phase 4).

### 3.4 Prometheus / Grafana / CSV exporter during the audit

| Check | Real output | Verdict |
|---|---|---|
| Prometheus reachable | `http://localhost:9090/api/v1/targets` returns the full target list | PASS |
| Metric names present | 55 names (`http_request_duration_seconds_*`, `nodejs_*`, `db_operations_total`, `events_published_total`, `notify_*`, `loadgen_*`, `csv_runs_info`, …) | PASS |
| `csv_exporter` samples | `curl :9101/metrics` → `csv_runs_info{runs=""} 0` and **zero** `csv_result` samples | **FAIL** |
| Why | `benchmark/analysis/csv_exporter.js:29` `const REQUIRED_VERSION = "v2-openloop"` but every real file says `loadgen_version=v3-three-variant` | owner: Siddharth |
| `check_panels.js --last 60m` | `Summary: 16 OK, 3 EMPTY, 0 ERROR` → `RESULT: FAIL (only cAdvisor panels may be EMPTY …)` — the 3 EMPTY are all **polling** panels (polling-app not running) | FAIL as written |
| Dashboard inventory | **one** dashboard, uid `event-vs-polling`, title *"ECS351: Event-Driven vs Polling Architectural Comparison"* | — |
| 3-variant coverage | `grep -c` over `benchmark/grafana/dashboards/event-vs-polling.json`: `modular` → **0**, `micro` → **0**, `csv_` → **0** | **FAIL** |
| Colour key | *"Event-Driven = blue · Polling = orange"* — no colour for modular or micro | FAIL |
| Screenshot | `benchmark/results/audit/grafana_dashboard.png` (16 685 bytes) — the page rendered dark/blank, not usable as evidence | PARTIAL |
| `generate_dashboard.py` | writes to the **same** filename `event-vs-polling.json` (`benchmark/generate_dashboard.py:668`) — running it would overwrite the existing dashboard, so the auditor did **not** run it | — |

### Phase 3 verdict: **PARTIAL**

The load generator itself is sound (self-test 6/6, v3, real SSE, one-variant-at-a-time runs work). The
*observability* half of the benchmark is not: the exact-results exporter exports nothing, the only dashboard is
the old two-variant one, and the microservices cannot be scraped at all.

---

## Phase 4 — Results and documentation review

### 4.1 `aggregate.js` mixes baseline, fault and burst runs into one summary

```
$ sed -n 61,63p benchmark/analysis/aggregate.js
  const files = fs.readdirSync(RESULTS_DIR).filter((f) => {
    return f.endsWith("-levels.csv") && !f.startsWith("_");
  });
```

That set is `e1-*` **plus** `e3_fault-*` **plus** `e8_burst-*`. Evidence in `benchmark/results/summary.csv`
(`run_count` column): event@200 = 5 (3 e1 + 2 e8), modular@200 = 8 (6 e1 + 2 e8), micro@100 = 8 (6 e1 + 2 e3),
micro@200 = 8 (6 e1 + 2 e8). Fault- and burst-condition rows are therefore inside "baseline" medians.
Owner: Siddharth.

### 4.2 Every micro/modular E1 CSV contains a second, completely failed run

```
e1-event_run1-levels.csv   4 rows:  (10,0,80) (50,0,405) (100,0,802) (200,0,1603)     ← timeouts, delivered
e1-micro_run1-levels.csv   8 rows:  (10,74,0) (50,372,0) (100,753,0) (200,1496,0)     ← first batch: FAILED
                                     (10,0,81) (50,0,397) (100,301,313) (200,1212,0)  ← second batch
e1-modular_run1-levels.csv 8 rows:  (10,75,0) (50,368,0) (100,759,0) (200,1489,0)     ← first batch: FAILED
                                     (10,0,80) (50,0,399) (100,0,796) (200,0,1604)    ← second batch
```
(format: `(users, delivery_timeouts, delivery_n)`). The failed rows also carry `ingest_errors` of 80–1606, i.e.
**every** ingest request errored. Event files have only 4 rows and are all clean.

Consequence — `summary.md`'s "Timeouts" column is a median over good *and* failed rows:
modular@10 = median(75,0,76,0,77,0) = **37.5**, modular@50 = **184**, modular@100 = **373**.
In the **successful** modular runs the timeout count is **0 at every level**, and the auditor reproduced
**0 timeouts** at 10/50/100/200 in an independent modular smoke run (§3.2).

Therefore `docs/FINAL_REPORT.md` §1.5 — *"Modular Monolith had 37–369 timeouts per step even at low load,
suggesting the synchronous GOAL_CPU_MS=10 ms busy loop … blocked the event loop"* — is **not supported by the
data**: the timeouts come from a failed batch of runs, not from the monolith. Owner: Siddharth.

### 4.3 The team's own two summary documents contradict each other

| H | `benchmark/docs/HYPOTHESIS_SCORECARD.md` | `docs/FINAL_REPORT.md` |
|---|---|---|
| H1 | **CONFIRMED (HELD)** | **Partly Supported** (§1, §1.5) |
| H2 | **CONFIRMED (HELD)** | **Refuted** (§1, §4) |
| H3 | **CONFIRMED (HELD)** — "Microservices preserves 3/3 journeys … Monoliths lose ≥2" | **Partly Supported** — monoliths *not tested* (§5.3, §10) |
| H4 | **CONFIRMED (HELD)** — cites "E4 durability test suite" | `§10 Open Items`: *"E4 Durability experiment … not completed. H4 is unverified."* |
| H5/H6/H7 | **CONFIRMED (HELD)** | not contradicted, but see 4.4 |

Additionally the H1 pre-registered acceptance is arithmetically **not** met by the scorecard's own numbers:
`p95(Modular) + 50 ms < p95(Event)` → `74 + 50 = 124 > 111`. The scorecard still prints
`**HELD**` and then admits in the next line that "the adjacent gap … is 37 ms (approaching the 50 ms threshold)".
Owner: Siddharth (scorecard) / Sourabha (final report).

### 4.4 H7 burst numbers are cherry-picked from mixed rows

`e8_burst-*-levels.csv` (2 rows each, format `users, delivered, timeouts, p95`):

| file | row 1 | row 2 |
|---|---|---|
| event | 200, 856, 0, **0.422 s** | 200, 0, 744, (blank) |
| modular | 200, 0, 738, (blank) | 200, 850, 1, **5.767 s** |
| micro | 200, 0, 740, (blank) | 200, 0, 636, (blank) |

The scorecard quotes "Event: 422 ms (0 timeouts) < Modular: 5,767 ms < Micro: >8,000 ms" — i.e. the **good**
row for event and the **good** row for modular, while `>8 000 ms` for micro is inferred from the timeout value
(p95 is blank in both micro rows). Owner: Siddharth.

### 4.5 Other documentation findings

| # | Finding | Evidence | Owner |
|---|---|---|---|
| 1 | `FINAL_REPORT.md` §2 claims *"Grafana 3-variant dashboard — Done"* | `benchmark/grafana/dashboards/` contains only `event-vs-polling.json`; `modular`/`micro` appear 0 times in it | Siddharth |
| 2 | `FINAL_REPORT.md` §1.3 claims metrics are *"exported to CSV per run"* | `csv_exporter` exposes 0 `csv_result` samples (§3.4) | Siddharth |
| 3 | `ENVIRONMENT.md` §3 says *"Loadgen Exporter \| 9100 \| Exact CSV metrics exporter"* | `csv_exporter.js:27` listens on **9101**; 9100 is the loadgen's own metrics port | Siddharth |
| 4 | `ENVIRONMENT.md` §2 says micro *"512 MB per container"* | `docker inspect`: gateway = 256 MB | Poorna |
| 5 | `RUN_LOG.md` lists every E1 run twice | two time blocks, same CSV paths; event CSVs have 4 rows, micro/modular 8 | Siddharth |
| 6 | `FINAL_REPORT.md` Appendix A: `docker compose --profile event up -d` | there is **no** `event` profile — `config --services` shows the event services are unprofiled, so the flag is a no-op that only works by accident | Sourabha |
| 7 | `FINAL_REPORT.md` Appendix A: *"Run load generator (runs against all three simultaneously)"* | contradicts the one-variant-at-a-time methodology used for the real numbers | Sourabha |
| 8 | `ADR-001` referenced at `FINAL_REPORT.md:292` | `ls docs/adr/` → ADR-002…005 only (already listed as an open item) | Sourabha |
| 9 | `docs/img/` referenced by `FINAL_REPORT.md` §10 | directory does not exist (already listed as an open item) | Sourabha |
| 10 | `benchmark/docs/HYPOTHESES.md` pre-registration | first committed 2026-11-18, first e1 results 2026-11-26 → **pre-registration is valid** | — |
| 11 | `AGREEMENTS.md` journey steps | `ingest_received`, `data_saved`, `goal_evaluated`, `notification_created` seen; `sse_sent` never seen; gateway logs nothing | Poorna |

### Phase 4 verdict: **FAIL**

The raw CSVs are real and the pre-registration is honest, but the aggregation mixes three different experiment
types, contains a whole failed batch of runs, and the two headline documents disagree on four of seven
hypotheses. Two published claims (Grafana 3-variant dashboard, CSV export) are not backed by anything in the repo.
---

## Phase 5 — Scoreboard, problems, missing work

### 5.1 Scoreboard

| Phase | Area | Verdict |
|---|---|---|
| 1 | Repository, git, safety, owners | **PASS** (warning: 29 Dataset CSVs / 589 MB committed) |
| 2 | Event-Driven (:5001) | **PASS** (2 test-code defects, 0 application defects) |
| 2 | Modular Monolith (:5011) | **PARTIAL** (everything functional passed; `QUIET=1` hides logs, `FAULT_NOTIFICATIONS` not runtime-tested) |
| 2 | Microservices (:5021) | **PARTIAL** (functional PASS; unit tests not runnable, 5 dead Prometheus targets, gateway logs no journeys, documented `--scale` command fails) |
| 3 | Load generator + smoke runs | **PARTIAL** (loadgen sound, self-test 6/6; exporter exports nothing, dashboard is 2-variant only) |
| 4 | Results & documentation | **FAIL** (aggregation mixes experiments + a failed run batch; scorecard and final report contradict on H1–H4) |
| 5 | This report | DONE |

**Overall verdict: NOT READY TO SUBMIT as-is.** The application itself is in good shape — all three styles pass the
same behaviour flow and the same contract tests, and the architecture comparison is reproducible. What is not
ready is the *measurement and reporting layer*: the published numbers are aggregated over a failed batch of runs
and over fault/burst CSVs, the two summary documents disagree, and Grafana/Prometheus cannot show the
microservices at all.

### 5.2 Problems, by owner

**Sourabha (repo root, Frontend_Shared, Event-Driven, contract tests, integration)**

| # | Problem | Evidence |
|---|---|---|
| S1 | 29 `Dataset/` CSVs (589 MB on disk, `.git` 118 MB) are committed; no root `.gitignore` | §1.4 |
| S2 | `docker-compose.yml` gives Event-Driven services **no** profile, so `--profile micro`/`--profile modular` also starts `event-app`, `mongo-event`, `redis-event` | `compose --profile event config --services` |
| S3 | Contract test `4.1` fails on **all three** styles (`steps=0`) — same defect, three times | `contract_js.txt` ×3 |
| S4 | Contract test `2.5`/`3.4` look for `g._id`/`data.totalSteps` instead of `goalId`/`latestActivity.steps` | `contract.js:131`, `contract.test.js:302` |
| S5 | `FINAL_REPORT.md` Appendix A: non-existent `--profile event`, and "all three simultaneously" contradicts the methodology | §4.5-6/7 |
| S6 | `ADR-001` referenced but absent; `docs/img/` referenced but absent | §4.5-8/9 |

**Suhas (Modular Monolith)**

| # | Problem | Evidence |
|---|---|---|
| U1 | `FAULT_NOTIFICATIONS` exists in code but is `0` at runtime — the monolith half of H3 was never exercised | §2.M7 |
| U2 | `docker logs modular-app` is empty under `QUIET=1`, so log-based evidence is unavailable for this style | §2.M |

Nothing in the modular *code* failed this audit: 28/28 tests, module checker PASS and provably able to FAIL,
0 timeouts at every load level in my own run.

**Poorna (Microservices)**

| # | Problem | Evidence |
|---|---|---|
| P1 | **No `node_modules` in any `Microservices/*` directory** → `npm test` cannot run; `gateway` has no `test` script at all | §2.S6 |
| P2 | `Microservices/docker-compose.micro.yml` healthcheck = `node -e fetch(...)` + `timeout: 3s` under `cpus: 0.10` → node cold start alone is 2.5 s → `workout-service` permanently unhealthy → **documented `--scale` command cannot start the gateway** | §2.S7 |
| P3 | Gateway publishes **no journey log lines** (`0 lines` for a request id that three other services logged) | §2.S7 |
| P4 | `sse_sent` journey step never observed | §2.S7 |
| P5 | `gateway` memory limit is 256 MB while `ENVIRONMENT.md` says 512 MB per container | `docker inspect` |
| P6 | Micro collapses at 50–200 users in my smoke (15 → 56 → 308 timeouts); repeat probe at 100 users gave `delivered=0` — not stable | §3.2 |
| P7 | 12–45 % of cgroup periods throttled on every micro service under load; gateway (0.10) is the smallest slice on the critical path | §3.2 |

**Siddharth (benchmark: loadgen, Prometheus, Grafana, results)**

| # | Problem | Evidence |
|---|---|---|
| D1 | `prometheus.yml` scrapes `micro-*` hostnames that exist in **no** compose file → all 5 micro targets permanently `down` | §2.S7 |
| D2 | `csv_exporter.js` requires `loadgen_version === "v2-openloop"` but every file is `v3-three-variant` → `csv_result` = 0 samples, `csv_runs_info{runs=""} 0` | §3.4 |
| D3 | Only dashboard is `event-vs-polling.json`; **0** occurrences of `modular`, `micro`, `csv_`; colour key is event/polling only — yet `FINAL_REPORT.md` §2 claims "Grafana 3-variant dashboard: Done" | §3.4, §4.5-1 |
| D4 | `generate_dashboard.py` writes to the **same** filename and would overwrite the existing dashboard | `generate_dashboard.py:668` |
| D5 | `aggregate.js` globs every `*-levels.csv` → **e3 fault and e8 burst runs are inside the baseline medians** | §4.1 |
| D6 | `e1-micro_*` and `e1-modular_*` each contain a **second, fully failed run** (delivered=0, timeouts 74–1496, ingest_errors 80–1606); medians are computed over good+bad rows → the published "modular 37–369 timeouts" is an artefact | §4.2 |
| D7 | `HYPOTHESIS_SCORECARD.md` says H1–H7 all **CONFIRMED**; `FINAL_REPORT.md` says H1 partly supported, H2 **refuted**, H3 partly supported, H4 unverified | §4.3 |
| D8 | H1's own pre-registered inequality (`74 + 50 < 111`) is false but marked `HELD` | §4.3 |
| D9 | H7 burst figures cherry-pick the good row per variant; micro's `>8000 ms` is inferred from a blank p95 | §4.4 |
| D10 | `RUN_LOG.md` lists every E1 run twice | §4.5-5 |
| D11 | `ENVIRONMENT.md` calls port 9100 the "Exact CSV metrics exporter" (it is 9101) | §4.5-3 |
| D12 | `check_panels.js --last 60m` → `RESULT: FAIL` (3 EMPTY polling panels) | §3.4 |
| D13 | Grafana screenshot came out blank/dark — no usable visual evidence | §3.4 |

### 5.3 What is missing / what to do next (ordered)

1. **Fix `csv_exporter.js` version filter** (`v2-openloop` → `v3-three-variant`) and re-run `aggregate.js` — this alone changes several published numbers. *(Siddharth)*
2. **Delete or quarantine the failed batch** inside `e1-micro_run1..3` and `e1-modular_run1..3` (first 4 rows of each) and regenerate `summary.csv`/`summary.md`; re-issue the modular timeout claim. *(Siddharth)*
3. **Restrict `aggregate.js` to `e1-*`** (or add an explicit experiment tag column) so fault/burst runs never enter the baseline. *(Siddharth)*
4. **Reconcile `HYPOTHESIS_SCORECARD.md` with `FINAL_REPORT.md`** — one verdict per hypothesis; mark H4 as *unverified* until E4 runs. *(Siddharth + Sourabha)*
5. **Fix Prometheus micro target hostnames** (`micro-gateway` → `gateway`, `micro-telemetry` → `telemetry-service`, …) so the microservices are scrapeable. *(Siddharth)*
6. **Run `npm install` in each `Microservices/*` service and add a `test` script to `gateway`**, then re-run the micro unit tests. *(Poorna)*
7. **Fix the micro healthcheck** (use `wget`/`curl`, or `timeout: 5s`) so `docker compose … --profile micro up -d --wait --scale goal-service=2` completes; then re-run the scale experiment as E2. *(Poorna)*
8. **Make the gateway emit one journey log line per step** with the `X-Request-Id` it already echoes, and confirm `sse_sent`. *(Poorna)*
9. **Either add modular/micro panels to the dashboard or remove the "3-variant dashboard: Done" claim**; if regenerating, change `generate_dashboard.py`'s output filename first. *(Siddharth)*
10. **Run the monolith fault injection** (`FAULT_NOTIFICATIONS=1`) so H3 has both halves. *(Suhas)*
11. **Run E4 durability (kill-after-200, 20 trials)** or downgrade H4 to *not tested* in every document. *(team)*
12. **Re-run E1 with a single, verified batch per variant** (3 runs each, no failed rows) before quoting any latency number. *(Siddharth)*
13. **Reconcile `ENVIRONMENT.md`** with reality: gateway 256 MB, port 9101 = CSV exporter, no `event` profile. *(Siddharth + Sourabha)*
14. **Add `docs/img/` + ADR-001**, or strike them from `FINAL_REPORT.md`. *(Sourabha)*
15. **Add a root `.gitignore` and stop tracking `Dataset/`** (589 MB in git). *(Sourabha)*

### 5.4 What the auditor did *not* do

- No application file was modified; no `npm install` was run outside the allowed paths; `generate_dashboard.py` was
  **not** executed (it would overwrite the existing dashboard); no compose `down -v`, no `dropDatabase`, no `rm -rf`
  of any result; DB resets were only ever performed through the team's own compose lifecycle; only one variant was
  running at any time (the exception being the 122 s scale experiment, after which the root stack was restored).
- Browser console output could not be captured (headless Chrome screenshot only) — **manual check required**.
- Monolith fault injection (H3 second half), E4 durability, E2 scale-out round 2 and E7 journey-rebuild from logs
  were **NOT RUN** — they are the team's open items, not something the auditor can do without changing compose files.
- `FAULT_NOTIFICATIONS=1` runtime test **NOT RUN** (would need a compose env change).

---

*Auditor's evidence lives in `benchmark/results/audit/` and `benchmark/audit/`. Every number above is taken from
those files or from a command shown inline; nothing was estimated.*
