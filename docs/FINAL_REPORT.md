# PulseFlow — Final Project Report

**Course:** ECS351 Software Architecture and Design Patterns  
**Team:** Team PulseFlow · **Archetype:** A · **Date:** 2026-12-06  
**Members:** Sourabha B N (`24UG00381`), Suhas S (`24UG00382`), Poornachandra P H (`24UG00368`), H Siddharth Raju (`24UG00353`)

---

## 1. Summary

PulseFlow is a fitness tracking and personalized recommendation backend whose core user journey logs daily steps (`POST /api/telemetry/steps`), evaluates active step goals, and pushes a real-time `GOAL_REACHED` notification to the browser over Server-Sent Events (SSE). We built the same step-to-goal-to-SSE workflow in three architectural styles—**Event-Driven**, **Modular Monolith**, and **Microservices**—differing only in how components communicate and deploy.

- **Comparison 1 (Responsiveness):** Event-Driven and Modular Monolith tied within 4 ms across 10–200 concurrent users (`66 ms` vs `63 ms` delivery p95 at 10 users; `156 ms` vs `160 ms` at 200 users, with `0` timeouts). Microservices was far slower (`341 ms` p95 at 10 users, `7,784 ms` with `65.5%` timeouts at 100 users, and `100%` timeouts at 200 users under a `0.35`-CPU `goal-service` slice and `1 s` downstream timeout; **H1: Partly supported**). **Crossover:** no meaningful crossover between Event-Driven and Modular Monolith within 10–200 users; both cross the `20%` degradation threshold at `100` users (`+25.8%` and `+36.5%`), whereas Microservices crosses at `50` users (`+290.0%`).
- **Comparison 2 (Scalability):** Round 1 equal-CPU (`1.0` total CPU per variant) identified where each variant saturates, but Round 2 selective scale-out (adding replicas/CPU to `goal-service` alone) was not executed (**H2: Not tested**).
- **Comparison 3 (Fault Isolation & Crash Durability):** E3 fault-injection runs had invalid fault/probe instrumentation (**H3: Not tested**). In E4 crash durability (`20` kill-after-200 trials per variant), all three variants recorded `0` lost steps, most likely because local MongoDB writes finished within milliseconds before `docker kill` executed (**H4: Not supported by the data**).
- **Recommendation (ADR-007):** Choose the **Modular Monolith** for single-node deployments up to ~100 concurrent users per node. It matches Event-Driven delivery latency (`63–160 ms` p95, `0` timeouts) while persisting to MongoDB before returning HTTP `200`, enforcing module boundaries (`check-modules.js`), and supporting multi-replica SSE fan-out via Redis.

---

## 2. Features Completed

| Feature | Status | Code Location | Shown in Demo? |
| :--- | :--- | :--- | :--- |
| Step & calorie ingest (`POST /api/telemetry/steps`) | Done | `Event_Driven/Event_Backend/src/routes/telemetry.js`<br>`Modular_Monolith/Modular_Backend/src/modules/telemetry/index.js`<br>`Microservices/telemetry-service/src/routes/telemetry.js` | Yes (via `compare.html`) |
| Period-aware goal creation & evaluation (`POST /api/goals`) | Done | `Event_Driven/Event_Backend/src/controllers/goalController.js`<br>`Modular_Monolith/Modular_Backend/src/modules/goals/index.js`<br>`Microservices/goal-service/src/controllers/goalController.js` | Yes (via `compare.html`) |
| Real-time goal-reached notification over SSE | Done | `Event_Driven/Event_Backend/src/controllers/notificationController.js`<br>`Modular_Monolith/Modular_Backend/src/notifications/NotificationHub.js`<br>`Microservices/notification-service/src/notifications/NotificationHub.js` | Yes (via `compare.html`) |
| Dashboard summary (`GET /api/dashboard/:userId`) | Done | `Event_Driven/Event_Backend/src/controllers/dashboardController.js`<br>`Modular_Monolith/Modular_Backend/src/modules/dashboard/index.js`<br>`Microservices/telemetry-service/src/controllers/dashboardController.js` | No |
| Workout start / live metrics / stop + recommendations | Done | `Event_Driven/Event_Backend/src/controllers/workoutController.js`<br>`Modular_Monolith/Modular_Backend/src/modules/workouts/index.js`<br>`Microservices/workout-service/src/controllers/workoutController.js` | No |
| Shared frontend & 3-variant race page (`compare.html`) | Done | `Frontend_Shared/index.html`<br>`Frontend_Shared/app.js`<br>`Frontend_Shared/compare.html` | Yes |
| Automated module-boundary enforcement (`check-modules.js`) | Done | `Modular_Monolith/Modular_Backend/scripts/check-modules.js` | No |
| Per-service database boundary check (`check-databases.js`) | Done | `Microservices/scripts/check-databases.js` | No |
| Prometheus metrics & Grafana 3-variant dashboard | Done | `Event_Driven/Event_Backend/src/metrics/index.js`<br>`Modular_Monolith/Modular_Backend/src/metrics/index.js`<br>`Microservices/shared/metrics.js`<br>`benchmark/grafana/dashboards/event-vs-polling.json` *(file name kept from earlier plan)* | Yes |
| Multi-variant SSE load generator & aggregator | Done | `benchmark/loadgen.js`<br>`benchmark/analysis/aggregate.js`<br>`benchmark/analysis/csv_exporter.js` | No |
| Legacy Polling baseline (archived, not compared) | Done (legacy) | `Polling/Polling_Backend/`<br>`benchmark/results/legacy_polling/` | No |

Heart rate, sleep, and weight models/routes (`Event_Driven/Event_Backend/src/models/HeartRate.js`, `Sleep.js`, `Weight.js`) exist in the schemas and UI, and dashboard/workout endpoints are implemented across variants, but were excluded from the load-test critical path so all three variants execute the exact same step-to-goal-to-SSE journey.

---

## 3. System Overview

A user creates a daily or weekly step goal (`POST /api/goals`), opens an SSE stream (`GET /api/notifications/:userId/stream`), and posts step counts (`POST /api/telemetry/steps`). Posting steps updates `FitnessData`, evaluates active goals (`GOAL_CPU_MS=10` ms of simulated CPU work via `burnCpu`), persists a `Notification` when `current >= target`, and pushes `GOAL_REACHED` over SSE.

**Variant A — Event-Driven (port 5001).** Ingest publishes `STEP_UPDATED` to an in-process `EventEmitter` (`eventBus.js`) and returns `200 OK` *before* MongoDB persistence or goal evaluation completes; `goalConsumer.js` emits `GOAL_REACHED`, creating the `Notification` and emitting `NOTIFICATION_CREATED` to push over SSE.

```mermaid
flowchart LR
    C[Browser / LoadGen] -->|POST /api/telemetry/steps| R[Express Telemetry Route]
    R -->|200 OK immediately| C
    R -->|EventBus.publish STEP_UPDATED| GC[goalConsumer in-process]
    GC -->|FitnessData upsert| DB[(MongoDB fitness_event)]
    GC -->|Goal.find + burnCpu 10 ms| DB
    GC -->|EventBus.publish GOAL_REACHED| NL[Notification Listener]
    NL -->|Notification.create| DB
    NL -->|EventBus.publish NOTIFICATION_CREATED| NC[notificationController]
    NC -->|SSE write| C
    C -->|GET /api/notifications/:userId/stream| NC
```

**Variant B — Modular Monolith (port 5011).** Modules communicate via direct synchronous function calls through public module facades (`src/modules/*/index.js`), returning `200 OK` *after* DB save and goal evaluation, and fan out SSE via `RedisHub`.

```mermaid
flowchart LR
    C[Browser / LoadGen] -->|POST /api/telemetry/steps| TM[telemetry module facade]
    TM -->|ingestSteps DB write| DB[(MongoDB fitness_modular)]
    TM -->|goals.evaluateGoals userId| GM[goals module facade]
    GM -->|Goal.find + burnCpu 10 ms| DB
    GM -->|notifications.createNotification| NM[notifications module facade]
    NM -->|Notification.create| DB
    NM -->|hub.publish| Hub[NotificationHub RedisHub]
    Hub -->|Redis PUBLISH| Redis[(redis-modular)]
    Redis -->|SUBSCRIBE| Hub
    Hub -->|SSE write| C
    C -->|GET /api/notifications/:userId/stream| NM
```

**Variant C — Microservices (gateway port 5021).** Each domain runs in its own container with its own MongoDB database, communicating over synchronous HTTP hops (`gateway` → `telemetry-service` → `goal-service` → `notification-service`).

```mermaid
flowchart LR
    C[Browser / LoadGen] -->|POST /api/telemetry/steps| GW[Gateway :5021]
    GW -->|HTTP + X-Request-Id| TS[telemetry-service :5022]
    TS -->|FitnessData save| DBt[(fitness_telemetry)]
    TS -->|HTTP POST /internal/evaluate| GS[goal-service :5023]
    GS -->|Goal.find + burnCpu 10 ms| DBg[(fitness_goals)]
    GS -->|HTTP POST /internal/notify| NS[notification-service :5024]
    NS -->|Notification.create| DBn[(fitness_notifications)]
    NS -->|Redis PUBLISH| Redis[(redis-micro)]
    Redis -->|SUBSCRIBE| NS
    NS -->|SSE write| C
    C -->|GET /api/notifications/:userId/stream| GW
    GW -->|proxy stream| NS
```

| Component | Single Responsibility |
| :--- | :--- |
| `telemetry` | Ingest steps/calories/distance, maintain `FitnessData`, serve dashboard read model |
| `goals` | Manage daily/weekly goals, run `burnCpu(GOAL_CPU_MS)`, detect `current >= target` |
| `notifications` | Persist `Notification` records, hold open SSE response streams, deliver events via `NotificationHub` |
| `workouts` | Track workout lifecycle (start/live/stop) and generate rule-based recommendations |
| `gateway` *(Microservices only)* | Route public `/api/*` paths to backend services and propagate `X-Request-Id` |

### 3.1 Earlier Diagrams and Plans

Our design changed twice before the final system. The earlier artifacts are preserved as they were made.

**Early system architecture board** *(TODO(team): add exact whiteboard date before submission)*.

![Early hand-drawn system architecture diagram](docs/img/early_architecture_board.jpg)

The initial whiteboard design depicted a single Event-Driven architecture: Data Sources (wearable watches, mobile sensors, gym equipment) → User Application → Event Producer (`STEP_UPDATED`) → Event Bus → Event Consumer, Recommendation Service, Database, Cache Layer (Redis), Cross-Cutting Services (Auth, API Gateway, Config), and Notifications (push, email, in-app).

Following professor feedback that our initial 5-second Polling vs. Event-Driven comparison (`benchmark/results/legacy_polling/`) was *"comparing an ant against a lion"*, we retired Polling and added Modular Monolith and Microservices (`docs/adr/ADR-001-three-styles-single-decision.md`), while omitting SMTP email, external wearables, and auth so load tests isolate communication overhead.

**Early Sprint 1 & Sprint 2 planning board** *(TODO(team): add exact sprint board date before submission)*.

![Early hand-drawn Sprint 1 and Sprint 2 task board](docs/img/early_sprint_board.jpg)

The initial sprint board organized four user stories across two sprints (Story 1: Dashboard summary API + Redis cache + circular goal ring, 5 pts; Story 2: Auto goal check on `STEP_UPDATED` → `GOAL_REACHED` in-app notification, 3 pts; Story 3: Workout start/live/stop + recommendations, 3 pts; Story 4: Completed workout summary on dashboard, 3 pts) split across Sourabha, Poorna, Siddharth, and Suhas.

Once the team pivoted to comparing three complete backend architectures, ownership reorganized around variants and shared infrastructure rather than feature slices across one codebase.

| Planned | Built | Reason for Change |
| :--- | :--- | :--- |
| Single Event-Driven architecture + 5 s Polling comparison | Three real-time SSE variants: Event-Driven, Modular Monolith, Microservices (Polling archived) | Professor review: 5 s Polling was an unfair "ant vs. lion" baseline (`ADR-001`) |
| Email + push + in-app notifications and Auth gateway | In-app SSE notifications + REST endpoints across all variants | Eliminated external SMTP/auth confounds to keep comparison fair |
| Feature-based team split on one backend | Variant-based team split (`Event_Driven/`, `Modular_Monolith/`, `Microservices/`, `benchmark/`) | Enabled parallel, independent implementation of three comparable architectures |

---

## 4. Comparisons at a Glance

| # | Characteristic | Styles Compared | Single Decision That Differs | Hypothesis (Short) | Result | Crossover |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | Responsiveness (delivery latency) | Event-Driven vs Modular Monolith vs Microservices | Component trigger mechanism: async in-process `EventEmitter` vs sync module facade call vs sync HTTP hops | Modular < Event < Micro at p95 under 50 clients (>50 ms gap) | **Partly supported** | No meaningful crossover in 10–200 users (20% degradation at 100u Event/Modular, 50u Micro) |
| 2 | Scalability (selective scale-out) | Microservices vs Modular Monolith vs Event-Driven | Deployment unit granularity (per-service scaling vs whole-monolith scaling) | Micro needs fewer total cores to keep p95 degradation ≤20% at 200u | **Not tested** | Not tested |
| 3 | Fault isolation & durability | Separate process vs shared process; async pre-save ack vs sync post-save ack | Two separate single-decision questions under one heading: process boundary (E3) and ack timing relative to DB write (E4) | Micro survives notification fault (H3); Event loses ≥1 acked step on kill (H4) | **H3:** Not tested<br>**H4:** Not supported by the data | No crossover within tested range |

---

## 5. Detailed Comparisons

### Comparison 1: Responsiveness — Event-Driven vs Modular Monolith vs Microservices

#### 1.1 What We Compared and Why

PulseFlow's core value is instant real-time feedback when a user hits a daily step goal. Slow goal evaluation or notification fan-out degrades live engagement. We compared three communication mechanisms under identical business logic and total CPU budget.

- **Decision that differs:** how step ingestion invokes goal evaluation and notification delivery—async in-process `EventEmitter` (`Event_Driven/Event_Backend/src/utils/eventBus.js`, returning `200 OK` before DB write) vs. direct synchronous in-process module facade calls (`Modular_Monolith/Modular_Backend/src/modules/*/index.js`, returning `200 OK` after DB write) vs. three synchronous HTTP hops across separate containers (`gateway` → `telemetry-service` → `goal-service` → `notification-service`).
- **Held constant:** business logic (`periodUtils`, goal comparison), `GOAL_CPU_MS=10` ms simulated CPU work (`burnCpu`), MongoDB 7 and Redis 7 images, total container CPU budget (`1.0` CPU per variant), offered load profile, and shared SSE client logic (`benchmark/loadgen.js`).

#### 1.2 Hypothesis

> As load grows from 10 to 200 simulated users, p50/p95 delivery latency order will be Modular Monolith lowest (direct call, same process), Event-Driven middle (in-process async, 2 extra DB ops), and Microservices highest (network hops: telemetry → goal → notification service), with a **>50 ms gap** between adjacent styles at p95 under 50 clients.

Reasoning: direct in-process function calls avoid both event-queue scheduling and TCP/HTTP serialization overhead, whereas three synchronous HTTP hops add serialization and network latency on every step update.

#### 1.3 Load-Test Methodology

| Item | Setting |
| :--- | :--- |
| Tool | Custom Node.js load generator (`benchmark/loadgen.js`), executed sequentially one variant at a time via `benchmark/scripts/e1_clean_rerun.sh` |
| Machine | Intel Core 7 150U (6 cores / 12 threads), 7.6 GiB RAM, Windows 11 + WSL2 / Docker Desktop (`benchmark/results/ENVIRONMENT.md`); load generator on the same host |
| Container limits | `1.0` total CPU per variant (`docker-compose.yml`); Microservices split `0.10` gateway, `0.25` telemetry, `0.35` goal, `0.20` notification, `0.10` workout |
| Journey | Create fresh user + daily step goal (target 500 steps) → open SSE stream (`GET /api/notifications/:userId/stream`) → post 500 steps (`POST /api/telemetry/steps`) → measure ingest-to-SSE delivery time; think time `1–6 s`, cycle `15 s`, delivery timeout `8 s` (`ENVIRONMENT.md`, section 4) |
| Load profile | Steps `10`, `50`, `100`, `200` users; `20 s` warm-up, `120 s` hold per step |
| Repeats | `3` independent sequential runs per variant (`run1–run3`); tables show the median (`benchmark/analysis/aggregate.js`) |
| Metrics | `notify_delivery_seconds` (p50, p95), `http_request_duration_seconds` ingest (p95), `delivery_timeouts` count and share, container `CPU / Notif` (ms), and `Memory RSS` (MB) scraped by Prometheus & Grafana |
| Knobs | `GOAL_CPU_MS=10`, `DOWNSTREAM_TIMEOUT_MS=1000` (Microservices) |

#### 1.4 Results

**Run 1 — clean sequential baseline across load steps (median of 3 runs, 2026-12-05)**

| Variant | Users | Delivery p50 / p95 (ms) | Ingest p95 (ms) | CPU / Notif (ms) | Gateway RSS (MB)* | Timeouts (share) | Degradation vs 10u |
| :--- | ---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Event-Driven | 10 | 35 / 66 | 11 | 95.3 | 88.2 | 0 (0%) | 0% |
| Event-Driven | 50 | 36 / 68 | 14 | 62.9 | 121.1 | 0 (0%) | +3.0% |
| Event-Driven | 100 | 40 / 83 | 17 | 52.3 | 123.2 | 0 (0%) | +25.8% |
| Event-Driven | 200 | 55 / 156 | 39 | 46.9 | 126.7 | 0 (0%) | +136.4% |
| Modular Monolith | 10 | 37 / 63 | 62 | 91.1 | 81.4 | 0 (0%) | 0% |
| Modular Monolith | 50 | 35 / 71 | 71 | 61.2 | 85.4 | 0 (0%) | +12.7% |
| Modular Monolith | 100 | 40 / 86 | 89 | 54.7 | 87.1 | 0 (0%) | +36.5% |
| Modular Monolith | 200 | 54 / 160 | 160 | 47.4 | 89.3 | 0 (0%) | +154.0% |
| Microservices | 10 | 66 / 341 | 374 | 36.2 | 65.1* | 0 (0%) | 0% |
| Microservices | 50 | 208 / 1,330 | 1,848 | 19.6 | 67.0* | 0 (0%) | +290.0% |
| Microservices | 100 | 6,098 / 7,784 | 3,613 | 45.2 | 70.2* | 395 (65.5%) | +2,182.7% |
| Microservices | 200 | — / — | 7,880 | — | 73.0* | 1,218 (100%) | N/A (100% timeout) |

*\*Note: In `summary.csv`, Microservices Memory RSS (`65.1–73.0 MB`) reflects the gateway container only. Across all 5 application containers combined in Grafana (`Total Memory RSS per Variant`), Microservices consumed **390 MiB mean / 405 MiB max**, compared to **82.6 MiB mean / 90.1 MiB max** for Modular Monolith and **105 MiB mean / 127 MiB max** for Event-Driven. At 200 users, Microservices timed out on 100% of delivery attempts (`1,218/1,218`), so delivery percentiles are undefined.*

**Summary of end-to-end delivery p95 latency across load levels**

| Users | Event-Driven p95 | Modular Monolith p95 | Microservices p95 |
| ---: | :---: | :---: | :---: |
| 10 | 66 ms | 63 ms | 341 ms |
| 50 | 68 ms | 71 ms | 1,330 ms |
| 100 | 83 ms | 86 ms | 7,784 ms (65.5% timeouts) |
| 200 | 156 ms | 160 ms | no deliveries (100% timeouts) |

**Grafana Observability Panels (10 → 50 → 100 → 200 Concurrent Users)**

Live dashboard captures from the clean E1 window (`docs/img/grafana_dashboard_full.png`; interactive dashboard at `http://localhost:3000`):

![Grafana Notification Delivery and Telemetry Ingest Latency](docs/img/grafana_latency.png)

*Figure 1 — **Row 1: Performance.** Notification Delivery Latency (log scale: Event mean 66.3 ms, Modular mean 76.9 ms, Micro max 8.50 s) and Telemetry Ingest Latency (Micro p95 hitting the 1 s timeout cap as load ramps).*

![Grafana Ingest Throughput, Total HTTP Requests/s, and Simulated Active Clients](docs/img/grafana_throughput.png)

*Figure 2 — **Row 2: Scalability & Throughput.** Offered-load verification across the 10 → 50 → 100 → 200 client staircase, ingest req/s (peak ~16 req/s), and internal HTTP hop amplification in Microservices (~61.6 req/s max total).*

![Grafana Total CPU Cores, Total Memory RSS, and CPU-ms per Notification](docs/img/grafana_resources.png)

*Figure 3 — **Row 3: Resource Efficiency and Cost.** Total CPU cores per variant (Event mean 0.089 / max 0.869; Modular mean 0.088 / max 0.868; Micro mean 0.144 / max 0.750), Total Memory RSS across service containers (Micro ~385–405 MiB vs Modular ~82–90 MiB vs Event ~97–127 MiB), and CPU-ms per delivered notification (Micro spikes when deliveries collapse).*

![Grafana Event-Loop Lag and Best-Effort Journey Failures](docs/img/grafana_reliability.png)

*Figure 4 — **Row 4: Fault Isolation, Error Rate & Stability.** Server 5xx error rate (Event/Modular 0%; Micro brief spike under saturation), Node.js event-loop lag p99 (Micro up to ~1.31 s vs 136–158 ms in the monoliths), and best-effort journey failures (0 ops/s in Event/Modular vs up to ~18 ops/s in Microservices).*

![Grafana Inter-Service Hop Latency and Database Operations Throughput](docs/img/grafana_hops_db.png)

*Figure 5 — **Row 5: Observability & Inter-Service Telemetry.** Microservices downstream HTTP call latency (p50 up to ~1.52 s, p95 up to ~2.00 s) and MongoDB operations throughput (Event peak ~203 ops/s, Modular ~186 ops/s, Micro ~137 ops/s).*

![Grafana Exact Results Same as CSV](docs/img/grafana_exact_results.png)

*Figure 6 — **Row 6: Exact Results (Same as CSV).** Table panels backed by `benchmark/analysis/csv_exporter.js`, which re-reads `benchmark/results/*-levels.csv` on every Prometheus scrape so dashboard numbers match the raw CSVs.*

Source: `benchmark/results/summary.md`, `benchmark/results/summary.csv`, `benchmark/results/e1-event_run[1-3]-levels.csv`, `benchmark/results/e1-modular_run[1-3]-levels.csv`, `benchmark/results/e1-micro_run[1-3]-levels.csv`, and Grafana dashboard captures under `docs/img/grafana_*.png` (full light/dark shots: `docs/img/grafana_dashboard_light.png`, `docs/img/grafana_dashboard_dark.png`, `docs/img/grafana_dashboard_full.png`).

#### 1.5 Does the Result Support the Hypothesis?

**Partly supported.** Microservices was slowest at every load step (`341 ms` p95 at 10 users vs `63–66 ms` for the two monoliths, and >50 ms slower at 50 users: `1,330 ms` vs `68–71 ms`). However, the predicted `>50 ms` gap between Modular Monolith and Event-Driven did **not** occur: Event-Driven (`68 ms` p95 at 50 users) and Modular Monolith (`71 ms` p95 at 50 users) were virtually identical across the entire 10–200 user range (`66` vs `63 ms` at 10u; `83` vs `86 ms` at 100u; `156` vs `160 ms` at 200u), with zero timeouts for both. One surprise: Microservices collapsed at 100–200 users (`65.5%` and `100%` timeouts) because its `1.0` total CPU split left `goal-service` with `0.35` CPU (~35 evals/s at `GOAL_CPU_MS=10` ms), overflowing the `1,000 ms` `DOWNSTREAM_TIMEOUT_MS`.

#### 1.6 Crossover Point

**No meaningful crossover within the tested range (10–200 users)** between Event-Driven and Modular Monolith (Run 1 rows 10–200: Modular was `3 ms` faster at 10u, Event was `3–4 ms` faster at 50–200u—all within measurement noise). Against the ≤20% latency degradation threshold, both Event-Driven (`+3.0%` → `+25.8%`) and Modular Monolith (`+12.7%` → `+36.5%`) cross `20%` between **50 and 100 users**, whereas Microservices crosses at **50 users** (`+290.0%`).

For PulseFlow: either monolith comfortably serves up to ~100 concurrent users on a single `1.0`-CPU node, while Microservices requires selective `goal-service` scaling.

#### 1.7 Trade-offs

| Better with Modular Monolith | Worse with Modular Monolith |
| :--- | :--- |
| Matches Event-Driven end-to-end delivery p95 (`63–160 ms`, `0%` timeouts) | Higher HTTP ingest p95 (`62–160 ms` vs `11–39 ms` in Event-Driven) because `burnCpu(10)` runs on the request path |
| Persists to MongoDB before returning HTTP `200` (`modules/telemetry/index.js`) | Single-process fault domain (H3 not isolated across process boundaries) |
| Enforces module boundaries (`check-modules.js`) and supports multi-replica SSE via `RedisHub` | Crosses the `20%` latency degradation threshold between 50 and 100 users (`+36.5%` at 100u) |

#### 1.8 Threats to Validity

- **Load generator shares the host with the app.** `loadgen.js` ran on the same 6-core/12-thread laptop as Docker Desktop, sharing CPU and loopback networking.
- **CPU work is simulated** (`GOAL_CPU_MS=10` busy loop), blocking the Node.js event loop more harshly than async I/O and saturating `goal-service`'s `0.35`-CPU cap.
- **More than one difference in Event-Driven:** Event-Driven also returns `200 OK` before awaiting MongoDB writes, whereas Modular Monolith and Microservices write before acknowledging.
- **Static code & container footprint analyses (see 1.9):** Extensibility (H5) and Cost (H6) were evaluated via code/configuration inspection and Grafana container telemetry rather than timed experiments.

#### 1.9 Extensibility (H5) and Cost (H6): Code and Configuration Analysis

- **H5 (pre-registered):** Modular Monolith changes the fewest files to add a new goal type (expected ≤3). Microservices changes ≤2 files, all inside `goal-service`. Event-Driven changes ≥4 files.
  - **Method:** static inspection of the files required to add a new goal metric (`active_minutes`) in each variant (not a timed developer experiment).
  - **Result:** Modular Monolith requires **3 files** (`Modular_Monolith/Modular_Backend/src/modules/goals/strategies/ActiveMinutesStrategy.js`, `Modular_Monolith/Modular_Backend/src/modules/goals/strategies/index.js`, `Modular_Monolith/Modular_Backend/src/models/Goal.js`); Microservices requires **2 files** inside `goal-service` (`Microservices/goal-service/src/controllers/goalController.js`, `Microservices/goal-service/src/models/Goal.js`); Event-Driven requires **4 files** (`Event_Driven/Event_Backend/src/models/Goal.js`, `Event_Driven/Event_Backend/src/controllers/goalController.js`, `Event_Driven/Event_Backend/src/consumers/goalConsumer.js`, `Event_Driven/Event_Backend/src/routes/telemetry.js`).
  - **Verdict:** **Supported** (Modular Monolith: 3 files; Microservices: 2 files in `goal-service`; Event-Driven: 4 files).

- **H6 (pre-registered):** Modular Monolith uses the fewest containers and least memory, Microservices the most, Event-Driven in the middle.
  - **Result:** Event-Driven and Modular Monolith each run as **1 application container** (Grafana total RSS `105 MiB` mean / `127 MiB` max for Event-Driven, and `82.6 MiB` mean / `90.1 MiB` max for Modular Monolith). Microservices runs **5 application containers** (`gateway`, `telemetry-service`, `goal-service`, `notification-service`, `workout-service`) plus its databases and Redis, consuming **390 MiB mean / 405 MiB max** across all service containers in Grafana (`Total Memory RSS per Variant`).
  - **Verdict:** **Supported** (Modular Monolith lowest at `82.6–90.1 MiB` and 1 app container; Event-Driven middle at `105–127 MiB` and 1 app container; Microservices highest at `390–405 MiB` and 5 app containers).

---

### Comparison 2: Scalability — Microservices vs Modular Monolith vs Event-Driven

#### 2.1 What We Compared and Why

To handle peak workout hours without over-provisioning, the architecture must scale the CPU-bound goal evaluator (`GOAL_CPU_MS=10` ms) efficiently. Microservices can scale `goal-service` alone; Modular Monolith scales the full monolith behind nginx; Event-Driven cannot scale across replicas without an external broker.

- **Decision that differs:** unit of deployment and scaling (individual domain service vs monolithic process).
- **Held constant:** `GOAL_CPU_MS=10` ms, business logic, MongoDB/Redis backends, and load generator parameters.

#### 2.2 Hypothesis

> When `GOAL_CPU_MS=10`, Microservices need fewer **total CPU cores** than Modular Monolith to keep p95 degradation ≤20% at 200 clients (by scaling only `goal-service`), while Event-Driven cannot replicate without a broker.

Reasoning: selective scaling allocates extra CPU only to the bottleneck evaluation service instead of duplicating all modules.

#### 2.3 Load-Test Methodology

Round 1 (equal `1.0` total CPU per variant) was completed in E1 (`benchmark/results/summary.md`) using `benchmark/loadgen.js` at `10`, `50`, `100`, and `200` users. Round 2 selective scale-out (adding replicas/CPU to `goal-service` in `docker-compose.micro.yml` and scaling Modular Monolith behind `Modular_Monolith/nginx-lb.conf`) was planned but not executed.

#### 2.4 Results

| Variant | Round 1 (`1.0` Total CPU) 20% Degradation Knee | Round 2 Selective Scale-Out (200 Users) |
| :--- | :--- | :--- |
| Event-Driven | Crossed at `100` users (`+25.8%`) | Not run (requires external broker) |
| Modular Monolith | Crossed at `100` users (`+36.5%`) | Not run (`nginx-lb.conf` multi-replica test pending) |
| Microservices | Crossed at `50` users (`+290.0%`) | Not run (`goal-service` scale-out pending) |

Source: `benchmark/results/summary.md` (Round 1 rows); no Round 2 scale-out CSVs exist in `benchmark/results/`.

#### 2.5 Does the Result Support the Hypothesis?

**Not tested.** Without Round 2 scale-out measurements comparing total CPU cores for scaled `goal-service` against scaled Modular Monolith replicas at 200 users, H2 cannot be confirmed or refuted.

#### 2.6 Crossover Point

**Not tested** (requires Round 2 scale-out runs to determine the user/core count where selective Microservices scaling outperforms full-monolith scaling).

#### 2.7 Trade-offs

Better with Microservices selective scaling (in theory): avoids replicating stateless gateway/telemetry containers when `goal-service` is CPU-bound. Worse: requires multi-container orchestration, uses `390–405 MiB` base memory across containers, and incurs baseline HTTP hop latency (`341 ms` at 10 users).

#### 2.8 Threats to Validity

- **Unexecuted Round 2:** Concluding H2 from Round 1 alone would be invalid because Round 1 capped total CPU at `1.0` core (`0.35` CPU for `goal-service`).
- **Event-Driven broker limitation:** Scaling Event-Driven across replicas requires replacing the in-process `EventEmitter` with a broker, changing the communication mechanism.

---

### Comparison 3: Fault Isolation & Durability — Microservices vs Modular Monolith vs Event-Driven

#### 3.1 What We Compared and Why

We examined two reliability questions: whether isolating notifications in a separate container keeps step ingest, dashboard reads, and goal saving working (`HTTP 200`) when notifications fail (H3), and whether acknowledging `POST /api/telemetry/steps` before MongoDB persistence loses acknowledged steps on a container kill (H4).

- **Decision that differs:** process boundary (separate `notification-service` container vs shared monolith process in E3) and acknowledgment timing relative to MongoDB write (async pre-save ack in Event-Driven vs sync post-save ack in Modular Monolith and Microservices in E4).
- **Held constant:** `GOAL_CPU_MS=10` ms, MongoDB 7 and Redis 7 backends, and REST API endpoints.

#### 3.2 Hypothesis

> **H3:** With the notification service/module failed, Microservices keep ingest + dashboard + goal-save working (`HTTP 200`), whereas each monolith loses at least 2 of those 3 journeys. **H4:** Event-Driven loses ≥1 acknowledged step in 20 trials of kill-after-200, whereas Modular Monolith and Microservices lose `0` (synchronous write before `HTTP 200`).

Reasoning: process isolation prevents a notification crash from taking down sibling endpoints, and returning `HTTP 200` before awaiting `FitnessData` persistence exposes an unpersisted crash window.

#### 3.3 Load-Test Methodology

- **E3 Fault Isolation (`benchmark/results/e3_fault-*`):** Tested fault injection (`FAULT_NOTIFICATIONS=1` / stopping `notification-service`) with synthetic endpoint probes. Audit of the 2026-12-05 runs revealed three instrumentation defects: under Fault A, Event-Driven and Modular Monolith still delivered notifications (flag inactive in container); the probe reported `notification_write=FAIL(500)` even at baseline; and Microservices E3 baseline recorded `0` delivered / `276` timeouts.
- **E4 Durability (`benchmark/scripts/e4_durability.sh`):** Executed `20` trials per variant on 2026-12-05: create a fresh user, `POST /api/telemetry/steps`, issue `docker kill` upon receiving `HTTP 200`, restart the container, and verify persisted step counts in MongoDB.

#### 3.4 Results

| Experiment | Variant | Trials / Runs | Measured Outcome | Verdict |
| :--- | :--- | ---: | :--- | :--- |
| E3 Fault Isolation (H3) | Event / Modular / Micro | Invalidated by audit | Fault flag inactive in monoliths; Micro baseline had `0` deliveries; probe URL/body failed at baseline | **Not tested** |
| E4 Durability (H4) | Event-Driven | 20 trials | `0/20` steps lost (`benchmark/results/e4_durability-event.csv`) | **Not supported by the data** |
| E4 Durability (H4) | Modular Monolith | 20 trials | `0/20` steps lost (`benchmark/results/e4_durability-modular.csv`) | *(Control — 0 lost as expected)* |
| E4 Durability (H4) | Microservices | 20 trials | `0/20` steps lost (`benchmark/results/e4_durability-micro.csv`) | *(Control — 0 lost as expected)* |

Source: `benchmark/results/e4_durability-event.csv`, `benchmark/results/e4_durability-modular.csv`, `benchmark/results/e4_durability-micro.csv`, `benchmark/results/RUN_LOG.md`.

#### 3.5 Does the Result Support the Hypothesis?

**H3: Not tested** (invalidated by defective fault flag and baseline probes). **H4: Not supported by the data.** Event-Driven lost `0` out of `20` acknowledged steps in `benchmark/results/e4_durability-event.csv`. Although `Event_Driven/Event_Backend/src/routes/telemetry.js` returns `200 OK` before awaiting `FitnessData.findOneAndUpdate`, in unloaded single-request trials the local MongoDB write finished within milliseconds—most likely before `docker kill` executed.

#### 3.6 Crossover Point

**No crossover within the tested range** (fault isolation and crash durability are binary outcomes at a fixed fault/kill trigger rather than load-step crossovers).

#### 3.7 Trade-offs

Better with sync post-save ack (Modular Monolith): eliminates the pre-save crash window in code (`modules/telemetry/index.js`). Worse: higher HTTP ingest p95 (`62–160 ms` vs `11–39 ms` in Event-Driven).

#### 3.8 Threats to Validity

- **Two decisions change at once in this comparison:** Comparing Microservices with the monoliths for fault isolation changes the process boundary, and comparing Event-Driven with the others for durability changes when the acknowledgment is sent. These are two separate single-decision questions placed under one heading, so a future run should treat them as two comparisons. Neither conclusion in this report depends on the combination, because H3 is *Not tested* and H4 is *Not supported*.
- **Unloaded E4 execution:** E4 ran single requests without concurrent `GOAL_CPU_MS=10` background load, allowing local MongoDB writes to finish before `docker kill` stopped the container.
- **E3 instrumentation failure:** Inactive `FAULT_NOTIFICATIONS=1` env var and failing baseline probes prevented any valid fault-isolation measurement.

---

## 6. Architecture Decision Record: Our Recommendation

**ADR-007: Use a Modular Monolith as PulseFlow's production architecture for up to about 100 concurrent users per node**

| Field | Content |
| :--- | :--- |
| **Title** | Use a Modular Monolith as PulseFlow's production architecture for up to about 100 concurrent users per node |
| **Status** | Accepted |
| **Context** | We compared three architectures that differ only in how components communicate (`ADR-001`), with the same business logic, `GOAL_CPU_MS=10` (`ADR-006`), and `1.0` total CPU per variant. Median of 3 clean runs (`benchmark/results/summary.md`): Event-Driven and Modular Monolith delivered the goal notification in `66 ms` and `63 ms` p95 at 10 users and `156 ms` and `160 ms` at 200 users, with `0` timeouts. Microservices needed `341 ms` at 10 users and timed out on `65.5%` of deliveries at 100 users and `100%` at 200 users, under a `0.35`-CPU `goal-service` slice and a `1 s` downstream timeout, while consuming `390–405 MiB` total memory across all 5 service containers vs `82.6–90.1 MiB` for Modular Monolith. Round 2 scale-out (H2), fault isolation (H3), and durability under load (H4) are not established by our data. |
| **Decision** | We choose the **Modular Monolith**. Performance did not separate it from Event-Driven, so the decision rests on design properties: it saves to MongoDB before returning `200`, it enforces module boundaries (`check-modules.js`), uses the least memory (`82.6–90.1 MiB`), and its notification hub already fans out through Redis so more replicas can be added. |
| **Alternatives considered** | **Event-Driven** — same measured latency, but it acknowledges before saving (a data-loss window by design, although E4 did not observe a loss) and its in-process event bus cannot reach other replicas without adding a broker. **Microservices** — isolates processes and databases, but on a `1.0` CPU budget with three synchronous HTTP hops it timed out at 100–200 users and consumed ~4.5× more memory (`390–405 MiB`). Its benefit from scaling only `goal-service` was not measured. |
| **Consequences (trade-offs)** | **Better:** the simplest deployment (`1` application container plus MongoDB and Redis, vs `9` containers for the Microservices stack), lowest memory footprint (`82.6–90.1 MiB`), `0` timeouts up to 200 users, enforced module boundaries. **Worse:** goal evaluation runs on the request path, so ingest p95 (`62–160 ms`) is higher than Event-Driven's (`11–39 ms`). A fault in one module can affect the whole process (not measured, H3). Delivery p95 exceeds the `20%` degradation threshold from 100 users. |
| **Governance / compliance** | CI runs `node Modular_Monolith/Modular_Backend/scripts/check-modules.js`. Grafana alerts when delivery p95 stays above `100 ms`. |
| **Related ADRs / notes** | `ADR-001` to `ADR-006` in `docs/adr/` (`ADR-001-three-styles-single-decision.md`, `ADR-002-sync-http-between-services.md`, `ADR-003-notification-fanout-redis-pubsub.md`, `ADR-004-module-boundaries-and-check-script.md`, `ADR-005-database-per-service.md`, `ADR-006-goal-cpu-ms-controlled-variable.md`). **Revisit if:** sustained load exceeds about `100` users per node (the 20% degradation crossover), `GOAL_CPU_MS` rises above `10 ms`, or a Round 2 scale-out run shows Microservices meeting the 20% target with fewer total cores. |

---

## 7. Design Patterns in Our Project

### 7.1 Observer / Publish-Subscribe (Behavioural) — Decoupled Step Event Dispatch

**Problem it solves here.** Step ingestion (`POST /api/telemetry/steps`) must trigger goal evaluation and SSE notification dispatch without coupling the HTTP route handler to downstream consumers.

**Where.** `Event_Driven/Event_Backend/src/utils/eventBus.js` (`EventBus.publish`) and `Event_Driven/Event_Backend/src/consumers/goalConsumer.js` (`eventBus.on(EVENTS.STEP_UPDATED, ...)`).

**How it works:**

```javascript
// Event_Driven/Event_Backend/src/utils/eventBus.js
class EventBus extends EventEmitter {
  constructor() {
    super();
    this.setMaxListeners(50);
  }

  publish(eventName, data) {
    if (eventsPublishedCounter) {
      eventsPublishedCounter.inc({ event: eventName });
    }
    this.emit(eventName, data);
  }
}
```

```mermaid
classDiagram
    class EventBus {
        +publish(eventName, data)
        +on(eventName, listener)
    }
    class TelemetryRoute {
        +postSteps(req, res)
    }
    class GoalConsumer {
        +onStepUpdated(data)
    }
    class NotificationListener {
        +onGoalReached(data)
    }
    class NotificationController {
        +onNotificationCreated(data)
    }
    TelemetryRoute --> EventBus : publish STEP_UPDATED
    EventBus --> GoalConsumer : notify
    GoalConsumer --> EventBus : publish GOAL_REACHED
    EventBus --> NotificationListener : notify
    NotificationListener --> EventBus : publish NOTIFICATION_CREATED
    EventBus --> NotificationController : notify
```

**Why this pattern fits.** Decouples consumer execution from the HTTP route handler, so a new consumer can subscribe without changing the ingest route. *Alternative considered:* an external message broker (RabbitMQ, Kafka, or Redis Streams). We did not use one for the event bus because it would add a network hop and a new container to the single-process Event-Driven variant, and the project compares communication styles, not brokers. The broker question comes back in the Consequences of ADR-007 (the in-process bus cannot fan out across replicas).

**Link to architecture.** Defines the core communication mechanism of Variant A (Event-Driven).

### 7.2 Facade (Structural) — Module Boundaries in the Modular Monolith

**Problem it solves here.** Prevents tight coupling across domain modules inside the Modular Monolith while keeping cross-module calls fast and synchronous in-process.

**Where.** `Modular_Monolith/Modular_Backend/src/modules/goals/index.js` (`evaluateGoals`, `getGoalViewsForUser`, `getActiveGoalViewsForUser`, `setDependencies`), enforced by `Modular_Monolith/Modular_Backend/scripts/check-modules.js`.

**How it works:**

```javascript
// Modular_Monolith/Modular_Backend/src/modules/goals/index.js
module.exports = {
  evaluateGoals,
  getGoalViewsForUser,
  getActiveGoalViewsForUser,
  setDependencies,
  routes: router,
};
```

```mermaid
classDiagram
    class TelemetryModule {
        +ingestSteps(data)
    }
    class GoalsFacade {
        +evaluateGoals(userId, requestId)
        +getGoalViewsForUser(userId)
        +setDependencies(deps)
    }
    class GoalRepository {
        +findUnachievedOrStale()
        +claimAchieved()
    }
    TelemetryModule --> GoalsFacade : calls public API only
    GoalsFacade --> GoalRepository : encapsulates persistence
```

**Why this pattern fits.** Hides Mongoose models (`Goal.js`) and repository internals behind each module's `index.js`, verified automatically by `check-modules.js`. *Alternative considered:* direct model imports across folders; rejected because it turns a modular monolith into a tangled big ball of mud (`docs/adr/ADR-004-module-boundaries-and-check-script.md`).

**Link to architecture.** Enforces logical service boundaries inside Variant B (Modular Monolith) without network overhead.

### 7.3 Strategy (Behavioural) — Goal Metric Extraction

**Problem it solves here.** Supports multiple goal metrics (`steps`, `calories`, `distance`) inside goal evaluation without branching logic in the evaluation loop.

**Where.** `Modular_Monolith/Modular_Backend/src/modules/goals/index.js` and `Modular_Monolith/Modular_Backend/src/modules/goals/strategies/` (`StepsStrategy.js`, `CaloriesStrategy.js`, `DistanceStrategy.js`, `index.js`).

**How it works:**

```javascript
// Modular_Monolith/Modular_Backend/src/modules/goals/index.js
const strategy = getStrategy(goal.type);
const current = strategy ? strategy.extractValue(userTotals) : 0;
const target = Number(goal.target) || 0;
if (current >= target) {
  await goalRepository.claimAchieved(goal._id, bounds.key, current);
}
```

```mermaid
classDiagram
    class GoalsFacade {
        +evaluateGoals(userId, requestId)
    }
    class StrategyRegistry {
        +getStrategy(type)
        +supportedGoalTypes()
    }
    class GoalStrategy {
        <<interface>>
        +extractValue(userTotals)
    }
    class StepsStrategy {
        +extractValue(userTotals)
    }
    class CaloriesStrategy {
        +extractValue(userTotals)
    }
    class DistanceStrategy {
        +extractValue(userTotals)
    }
    GoalsFacade --> StrategyRegistry : lookup by goal.type
    StrategyRegistry --> GoalStrategy
    GoalStrategy <|.. StepsStrategy
    GoalStrategy <|.. CaloriesStrategy
    GoalStrategy <|.. DistanceStrategy
```

**Why this pattern fits.** Adding a new goal metric only requires adding a strategy module and registering it in `strategies/index.js`. *Alternative considered:* hardcoded `switch (goal.type)` statements inside `evaluateGoals`; rejected to keep goal evaluation open for extension.

**Link to architecture.** Keeps domain logic clean and identical across goal types in the Modular Monolith.

### 7.4 Adapter (Structural) — In-Memory vs Redis SSE Notification Fan-Out

**Problem it solves here.** Allows notification delivery (`publish(userId, notification, requestId)`) to work identically in isolated unit tests (in-memory `Map`) and multi-replica deployments (Redis Pub/Sub fan-out) without changing the notifications controller or goals module.

**Where.** `Modular_Monolith/Modular_Backend/src/notifications/NotificationHub.js` (`NotificationHub`, `InMemoryHub`, `RedisHub`, `createNotificationHub`) and `Microservices/notification-service/src/notifications/NotificationHub.js`.

**How it works:**

```javascript
// Modular_Monolith/Modular_Backend/src/notifications/NotificationHub.js
function createNotificationHub(options = {}) {
  const useRedis = options.useRedis || options.redisUrl || options.redisPub
    || process.env.REDIS_URL || process.env.REDIS_HOST;
  if (useRedis) {
    return new RedisHub(options);
  }
  return new InMemoryHub(options);
}
```

```mermaid
classDiagram
    class NotificationHub {
        +register(userId, res)
        +unregister(userId, res)
        +deliverLocal(userId, notification, requestId)
        +publish(userId, notification, requestId)*
    }
    class InMemoryHub {
        +publish(userId, notification, requestId)
    }
    class RedisHub {
        -redisPub
        -redisSub
        +publish(userId, notification, requestId)
    }
    NotificationHub <|-- InMemoryHub
    NotificationHub <|-- RedisHub
```

**Why this pattern fits.** Isolates `ioredis` pub/sub mechanics from SSE stream management so unit tests run without Redis while production containers fan out notifications across replicas (`docs/adr/ADR-003-notification-fanout-redis-pubsub.md`). *Alternative considered:* direct Redis calls inside route handlers; rejected because it breaks unit testability and couples HTTP handlers to Redis.

**Link to architecture.** Bridges single-process SSE connections with horizontal container scaling in Modular Monolith and Microservices.

---

## 8. How We Used the AI Coding Agent

- **Scaffolding & instrumentation:** The team authored per-worker task specs (`benchmark/docs/TASK_SPEC.md`, `benchmark/docs/AGREEMENTS.md`, `benchmark/contract/API_CONTRACT.md`) defining ports, routes, `GOAL_CPU_MS` parity, and Prometheus metric names; the AI coding agent scaffolded the Modular Monolith module structure, Microservices gateway/services, Docker Compose profiles (`docker-compose.yml`), and Prometheus/Grafana configurations (`benchmark/prometheus/prometheus.yml`, `benchmark/generate_dashboard.py`).
- **Catching synthetic load-generator data:** Review caught an early version of `benchmark/loadgen.js` where the agent simulated SSE delivery latency with `Math.random()` and hardcoded empty-poll ratios. We had the agent rewrite `loadgen.js` to open real persistent SSE connections (`GET /api/notifications/:userId/stream`) and measure wall-clock delivery timestamps.
- **What the audit of the benchmark found:** Before the final report we audited our own results (`benchmark/docs/TEST_REPORT.md`). The audit showed that `benchmark/analysis/aggregate.js` read every `*-levels.csv` file, so fault-injection and burst runs were mixed into the baseline medians, and that several earlier summary documents disagreed with the raw CSVs. We re-ran E1 one variant at a time on 2026-12-05 and used only those runs for every number in this report (`benchmark/results/summary.md`).
- **What the audit found about the claims:** The audit also showed that three claims in the draft report were not backed by data: the H7 burst figures (no clean E8 run exists), the E3 fault-isolation results (the fault flag did not take effect and the baseline probe failed), and the E4 durability result (the kill happened after the write had already finished). We changed those hypotheses to *"Not tested"* or *"Not supported by the data"* instead of keeping the favourable wording.
- **Agent plans and audit artifacts:** `benchmark/PROGRESS.md`, `benchmark/docs/TEST_REPORT.md`, `benchmark/docs/TASK_SPEC.md`, `benchmark/progress/sourabha.md`, `benchmark/progress/suhas.md`, `benchmark/progress/poorna.md`, `benchmark/progress/siddharth.md`, and `benchmark/results/RUN_LOG.md`.

---

## 9. Open Items

- [ ] `TODO(team)`: add exact whiteboard date in Section 3.1 (`docs/img/early_architecture_board.jpg`) and commit both board photos (`docs/img/early_architecture_board.jpg`, `docs/img/early_sprint_board.jpg`) if not already in the repository.
- [ ] `TODO(team)`: add exact sprint board date in Section 3.1 (`docs/img/early_sprint_board.jpg`).
- [ ] `TODO(team)`: confirm Archetype letter with the professor if it differs from **A** in the title block.

---

## Appendix A — How to Reproduce

```bash
# 1. Verify module and database boundaries
node Modular_Monolith/Modular_Backend/scripts/check-modules.js
node Microservices/scripts/check-databases.js

# 2. Run clean sequential E1 benchmark (one variant at a time)
bash benchmark/scripts/e1_clean_rerun.sh

# 3. Regenerate median summary tables (benchmark/results/summary.md & summary.csv)
node benchmark/analysis/aggregate.js

# 4. CSV → Prometheus exporter for the Grafana "Exact Results" row
node benchmark/analysis/csv_exporter.js

# 5. Dashboards: Grafana http://localhost:3000 · Prometheus http://localhost:9090
docker compose up -d prometheus grafana
```

---

## Appendix B — Raw Data

| File | Contents |
| :--- | :--- |
| `benchmark/results/summary.md` & `summary.csv` | Aggregated medians across 3 sequential runs per variant (2026-12-05) |
| `benchmark/results/e1-event_run[1-3]-levels.csv` | Event-Driven E1 raw per-step metrics (`10`, `50`, `100`, `200` users) |
| `benchmark/results/e1-modular_run[1-3]-levels.csv` | Modular Monolith E1 raw per-step metrics (`10`, `50`, `100`, `200` users) |
| `benchmark/results/e1-micro_run[1-3]-levels.csv` | Microservices E1 raw per-step metrics (`10`, `50`, `100`, `200` users) |
| `benchmark/results/e4_durability-event.csv` | Event-Driven E4 kill-after-200 durability log (`20` trials, `0` lost) |
| `benchmark/results/e4_durability-modular.csv` | Modular Monolith E4 kill-after-200 durability log (`20` trials, `0` lost) |
| `benchmark/results/e4_durability-micro.csv` | Microservices E4 kill-after-200 durability log (`20` trials, `0` lost) |
| `benchmark/results/e3_fault-*` | E3 fault runs (excluded from claims due to audit findings; see Comparison 3) |
| `benchmark/results/ENVIRONMENT.md` | Host CPU, RAM, OS, and Docker container resource limits |
| `benchmark/results/RUN_LOG.md` | Chronological log of all benchmark runs |
| `benchmark/results/legacy_e1_20261126/` | Superseded November 26 E1/E8 CSVs (archived) |
| `benchmark/results/legacy_polling/` | Archived legacy Polling vs Event-Driven runs |
| `docs/img/grafana_*.png` | Grafana dashboard captures (full page + one crop per characteristic row) |
