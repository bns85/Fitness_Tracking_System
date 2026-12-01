# PulseFlow — Independent Test Report

<!-- AUDIT PROGRESS: phases done: 1, 2-Event-Driven, 2-Modular next: 2-Microservices -->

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
