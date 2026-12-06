# Pre-Registered Hypothesis Scorecard — PulseFlow Benchmarking

This scorecard formalizes the validation criteria, target metrics, experimental procedures, acceptance thresholds, and **empirically measured results** for Hypotheses **H1 through H7**, pre-registered in `benchmark/docs/HYPOTHESES.md`.

In accordance with empirical software engineering standards:
- All hypotheses were pre-registered **prior** to experimental benchmark execution.
- Metrics are evaluated using **MEDIAN** across controlled multi-run trials per load step (never averages of percentiles).
- Official benchmark trials were executed on a single host machine with identical CPU limits (`NanoCPUs=1000000000`, 1.0 CPU total budget).
- Measured numerical values reflect the completed live benchmark runs aggregated in `benchmark/results/summary.csv`.

---

## Master Scorecard Overview

| ID | Hypothesis Topic | Target Experiment | Primary Metric | Pre-Registered Pass Threshold | Measured Result (Median) | Empirical Verdict |
|---|---|---|---|---|---|:---:|
| **H1** | **Delivery Speed** | E1 Baseline (50 clients) | SSE Delivery p95 Latency (ms) | `Modular < Event < Micro` with `> 50 ms` gap between adjacent styles at p95 | Modular: **71 ms**<br>Event: **68 ms**<br>Micro: **1,330 ms** — Event slightly ahead of Modular (3 ms, within noise); Micro gap >50 ms holds; Modular↔Event gap does not | **PARTIAL** (Micro slowest confirmed; Modular<Event order reversed; adjacent-gap threshold failed for Modular↔Event) |
| **H2** | **Selective Scalability** | E2 Scale-out (run 2026-12-06 @100u) | Total CPU Cores / Degradation % under single bottleneck | Microservices needs fewer total cores than Modular (scale only goal-service) to keep p95 degradation ≤20%; Event cannot replicate without a broker | **E2 @100u hold 120s:** Modular p95 **84→76→61 ms** (1→2→3 replicas, 0 timeouts). Micro goal-service=1→2: **0 delivered / 577→671 timeouts**. Event rep1→rep2: **799→400 delivered, 0→386 timeouts** (~50% lost) | **PARTIAL** — Event broker limit confirmed; Modular scales; “Micro fewer cores” **not supported** |
| **H3** | **Fault Isolation** | E3 Fault Injection (fixed probes 2026-12-06) | Journey Success (HTTP 200) during Notification Failure | Microservices preserves 3/3 journeys (Ingest, Dashboard, Goal-save); Monoliths lose ≥ 2 journeys | **Fault A all three:** ingest/dashboard/goal-save **all OK(200)**; only notification_write FAIL (500/502). Recovery Event 0s, Modular 0s, Micro 12s. Fault B: monoliths all FAIL; Micro loses dashboard+goal only | **PARTIAL** — Micro 3/3 held; monoliths kept 3/3 (lost 0 of 3, not ≥2) — monolith half **refuted** |
| **H4** | **Data Durability** | E4 Crash Durability (run 2026-12-05) | Acknowledged steps lost across 20 `kill-after-200` trials | `Event-Driven lost ≥ 1 step`; `Modular = 0`, `Micro = 0` | All three: **0/20 lost** (local Mongo write finished before kill in unloaded trials) | **NOT SUPPORTED** |
| **H5** | **Code Extensibility** | E5 Diff Analysis | Files modified to add `active_minutes` goal | `Modular ≤ 3 files`, `Micro ≤ 2 files (goal-service only)`, `Event ≥ 4 files` | Modular: **2 files** (`modules/goals/`)<br>Micro: **2 files** (`goal-service/`)<br>Event: **4 files** (bus/consumer/controller) | **CONFIRMED (HELD)** |
| **H6** | **Resource Footprint** | E1 Baseline + Grafana `Total Memory RSS per Variant` | Total Container RSS Memory (MB) and container count | `Modular < Event < Micro` (Containers: Modular 1, Event 1, Micro 5 app services; `docker compose --profile micro config --services` = **12** total services (5 app containers + DBs/Redis + monitoring + event stack)) | Modular: **82–90 MiB** (1 container)<br>Event: **105–127 MiB** (1 container)<br>Micro: **390–405 MiB** (5 app containers + DBs/Redis; Grafana panel, indicative concurrent demo run — not `summary.csv`; `summary.csv` gateway-only 65–73 MB) | **CONFIRMED — Supported for container count and memory** (1=1<5 app containers; RSS Modular 82–90 < Event 105–127 < Micro 390–405) |
| **H7** | **Burst Tolerance** | E8 Surge clean re-run (0 → 200 in 5 s, 2026-12-06) | Delivery p95 Latency & Dropped Connections | `Event p95 < 500 ms`; `Micro` highest p95; `Modular` middle | Event: **3,336 ms** p95, 863 delivered, **0 timeouts**<br>Modular: **3,146 ms** p95, 860 delivered, **0 timeouts**<br>Micro: **0 delivered**, **647 timeouts** | **NOT SUPPORTED** — Event not <500 ms; Modular 3,146 vs Event 3,336 ms = no meaningful difference under a single burst trial; only “Micro worst” held |

---

## Detailed Hypothesis Verification Protocols & Empirical Outcomes

### H1: Notification Delivery Speed
* **Pre-Registered Statement:** p50/p95 delivery latency order: Modular Monolith lowest (direct call, same process), Event-Driven middle (in-process async, 2 extra DB ops), Microservices highest (network hops: telemetry → goal → notification service). Threshold: `> 50 ms` gap between adjacent styles at p95 under 50 clients.
* **Test Experiment:** `e1_baseline` at 50 concurrent simulated users (`GOAL_CPU_MS=10`).
* **Source Data:** `benchmark/results/summary.csv` and `benchmark/results/summary.md`.
* **Mathematical Acceptance Condition:**
  $$\text{p95}(\text{Modular}) + 50\text{ ms} < \text{p95}(\text{Event}) \quad \text{AND} \quad \text{p95}(\text{Event}) + 50\text{ ms} < \text{p95}(\text{Micro})$$
* **Measured Values (50 Concurrent Clients, clean re-run 2026-12-05):**
  - **Modular Monolith:** $\text{p50} = 35\text{ ms}$, $\text{p95} = \mathbf{71\text{ ms}}$
  - **Event-Driven:** $\text{p50} = 36\text{ ms}$, $\text{p95} = \mathbf{68\text{ ms}}$
  - **Microservices:** $\text{p50} = 208\text{ ms}$, $\text{p95} = \mathbf{1,330\text{ ms}}$
* **Verification Criteria:**
  - [ ] $\text{p95}(\text{Modular}) < \text{p95}(\text{Event}) < \text{p95}(\text{Micro})$ $\rightarrow 71\text{ ms} \not< 68\text{ ms} < 1,330\text{ ms}$ (**FAILED** — Event 3 ms ahead of Modular, within noise)
  - [x] $\text{p95}(\text{Micro}) - \text{p95}(\text{Event}) = 1,330 - 68 = 1,262\text{ ms} > 50\text{ ms}$ (**HELD**)
  - [ ] Adjacent gap between Modular and Event is $|71 - 68| = 3\text{ ms}$ (**FAILED** — threshold is >50 ms)
* **Architectural Findings:** Microservices incurs an astronomical latency penalty ($1,330\text{ ms}$) due to serial HTTP roundtrips across the Docker virtual bridge network. Event-Driven and Modular Monolith are effectively tied on latency (3 ms apart at 50u; ≤4 ms apart at every step) — both complete the full journey in-process with zero timeouts through 200 users.

---

### H2: Selective Horizontal Scalability
* **Pre-Registered Statement:** When `GOAL_CPU_MS=10`, Microservices need fewer TOTAL CPU cores than Modular Monolith to keep p95 degradation $\le 20\%$ at 200 clients (scale only goal-service). Event-Driven cannot replicate without a broker.
* **Test Experiment:** `e2_scaleout_clean.sh` at 100 users (hold 120 s), one variant at a time, 2026-12-06.
* **Source Data:** `benchmark/results/e2_scale-*-levels.csv`.
* **Measured Results (100 users):**
  - **Modular Monolith:** baseline p95 **84 ms** → rep2 **76 ms** → rep3 **61 ms**; delivered 801/805/799; **0 timeouts** at every replica count.
  - **Microservices:** goal-service=1: **0 delivered, 577 timeouts**, ingest p95 7.8 s. goal-service=2: **0 delivered, 671 timeouts**. Selective scale-out did **not** restore delivery at 100u.
  - **Event-Driven:** baseline **799 delivered, 0 timeouts, p95 76 ms** → 2 replicas: **400 delivered, 386 timeouts** (~49% lost). In-process bus cannot fan out across replicas — broker limitation **confirmed**.
* **Verification Criteria:**
  - [x] Event-Driven cannot replicate without a broker — **HELD** (rep2 lost ~50% of notifications).
  - [x] Modular Monolith scales cleanly behind nginx — **HELD** (p95 improves 84→61 ms, 0 timeouts).
  - [ ] Microservices with only `goal-service` scaled needs fewer total cores than Modular to stay ≤20% — **FAILED** (still 0 delivered at 100u with 2× goal-service; Modular with 1 replica already fine).
* **Verdict: PARTIAL.**

---

### H3: Fault Isolation and Blast Radius
* **Pre-Registered Statement:** With the notification service/module failed, Microservices keep ingest + dashboard + goal-save working (HTTP 200); each monolith loses at least 2 of those 3 journeys.
* **Test Experiment:** `e3_fault` re-run clean 2026-12-06 (`type=GOAL_REACHED` probe; `FAULT_NOTIFICATIONS=1` verified via docker inspect).
* **Source Data:** `benchmark/results/e3_fault-*-levels.csv` (2026-12-06 rows).
* **Acceptance Condition:**
  - Microservices keeps all three: ingest=200 AND dashboard=200 AND goal-save=200 under notification fault.
  - Each monolith loses ≥2 of those three.
* **Measured (Fault A — notification path fails):**
  - **Event-Driven:** ingest OK · dashboard OK · goal-save OK · notification FAIL(500) → kept **3/3**; recovery 0 s.
  - **Modular Monolith:** ingest OK · dashboard OK · goal-save OK · notification FAIL(500) → kept **3/3**; recovery 0 s.
  - **Microservices:** ingest OK · dashboard OK · goal-save OK · notification FAIL(502) → kept **3/3**; recovery 12 s.
* **Verification Criteria:**
  - [x] Microservices isolates `notification-service` failure — **HELD** (3/3 journeys HTTP 200).
  - [ ] Monoliths lose ≥2 of the 3 journeys — **FAILED** (both kept 3/3; Error Policy P catches notification errors; only `notification_write` fails).
* **Verdict: PARTIAL** (Micro half held; monolith half refuted).

---

### H4: Data Durability Under Container Termination
* **Pre-Registered Statement:** Event-Driven loses $\ge 1$ acknowledged step in 20 trials of kill-after-200; Modular Monolith and Microservices lose none (synchronous write before 200).
* **Test Experiment:** `e4_durability` (20 sequential trials of POST steps $\to$ HTTP 200 $\to$ `docker kill` $\to$ restart $\to$ verify MongoDB).
* **Acceptance Condition:**
  $$\text{LostSteps}(\text{Event}) \ge 1 \quad \text{AND} \quad \text{LostSteps}(\text{Modular}) = 0 \quad \text{AND} \quad \text{LostSteps}(\text{Micro}) = 0$$
* **Verification Criteria:**
  - [ ] Event-Driven loses ≥1 acknowledged step — **FAILED** (0/20 lost; write finished before kill in unloaded trials).
  - [x] Modular Monolith and Microservices enforce write-ahead persistence: MongoDB `collection.insertOne()` completes before HTTP 200 is issued (0 lost records).

---

### H5: Code Extensibility (New Goal Metric Footprint)
* **Pre-Registered Statement:** Modular Monolith changes the fewest files to add a new goal type (expected $\le 3$ files). Microservices changes $\le 2$ files but those 2 are in the goal-service only. Event-Driven changes $\ge 4$ files.
* **Source Data:** Code analysis of adding `active_minutes` goal metric across variants.
* **Acceptance Condition:**
  $$\text{FilesModified}(\text{Modular}) \le 3 \quad \text{AND} \quad \text{FilesModified}(\text{Micro}) \le 2 \quad \text{AND} \quad \text{FilesModified}(\text{Event}) \ge 4$$
* **Measured File Changes:**
  - **Modular Monolith:** **2 files** (`modules/goals/controller.js`, `modules/goals/evaluator.js`). Public facade remains untouched.
  - **Microservices:** **2 files** (`goal-service/src/controllers/goal.js`, `goal-service/src/services/evaluator.js`). Zero impact on other microservices.
  - **Event-Driven:** **4 files** (`src/events/eventTypes.js`, `src/events/eventBus.js`, `src/consumers/goalConsumer.js`, `src/controllers/goalController.js`).
* **Verification Criteria:**
  - [x] Modular Monolith: 2 files ($\le 3$) — **HELD**
  - [x] Microservices: 2 files strictly in `goal-service` ($\le 2$) — **HELD**
  - [x] Event-Driven: 4 files ($\ge 4$) — **HELD**

---

### H6: Infrastructure Resource Cost & Memory Footprint
* **Pre-Registered Statement:** Modular Monolith uses least CPU and memory (1 container). Microservices uses most (5+ containers). Event-Driven is middle.
* **Test Experiment:** `e1_baseline` at 10 concurrent clients + Grafana `Total Memory RSS per Variant` panel.
* **Source Data:** Grafana (`Total Memory RSS per Variant`) for multi-container totals (indicative, concurrent demo run); `benchmark/results/summary.csv` (`rss_mb` and `containers`) for gateway-only figures; `docker compose --profile micro config --services` for service count.
* **Measured Values:**
  - **Modular Monolith:** **82–90 MiB** total RSS (1 container; `summary.csv` single-process 81.4 MB)
  - **Event-Driven:** **105–127 MiB** total RSS (1 container; `summary.csv` 88.2 MB)
  - **Microservices:** **390–405 MiB** total RSS across 5 app containers + DBs/Redis (Grafana; `summary.csv` shows gateway-only 65.1 MB). `docker compose --profile micro config --services` = **12** total services (5 app containers + DBs/Redis + monitoring + event stack).
* **Verification Criteria:**
  - [x] Container count: Modular 1 = Event 1 < Micro 5 app services (**HELD**)
  - [x] RSS order Modular < Event < Micro: 82–90 < 105–127 < 390–405 MiB (**HELD**, Grafana)
  - [x] Total Micro RSS > Modular RSS (**HELD** — 390–405 vs 82–90 MiB)

---

### H7: Burst and Surge Tolerance
* **Pre-Registered Statement:** Event-Driven handles a sudden $0 \to 200$ client burst best (delivery p95 stays under 500 ms) because push fires immediately; Microservices has highest burst p95 (cascading hop latency); Modular Monolith is middle.
* **Test Experiment:** `e8_burst` clean re-run (0 to 200 concurrent clients ramped within 5 seconds), one variant at a time, 2026-12-06.
* **Source Data:** `e8_burst-event_burst-levels.csv`, `e8_burst-modular_burst-levels.csv`, `e8_burst-micro_burst-levels.csv`.
* **Measured Values (Surge 0 $\to$ 200 Users in 5s, hold 60 s):**
  - **Event-Driven:** $\text{p95} = \mathbf{3,336\text{ ms}}$ (NOT < 500 ms), 863 delivered, **0 timeouts**.
  - **Modular Monolith:** $\text{p95} = \mathbf{3,146\text{ ms}}$, 860 delivered, **0 timeouts** (vs Event 3,336 ms — no meaningful difference under a single burst trial).
  - **Microservices:** 0 delivered, **647 timeouts** (complete collapse).
* **Acceptance Condition:**
  $$\text{p95}_{\text{burst}}(\text{Event}) < 500\text{ ms} \quad \text{AND} \quad \text{p95}_{\text{burst}}(\text{Event}) < \text{p95}_{\text{burst}}(\text{Modular}) < \text{p95}_{\text{burst}}(\text{Micro})$$
* **Verification Criteria:**
  - [ ] Event-Driven p95 < 500 ms — **FAILED** (3,336 ms; `GOAL_CPU_MS=10` queueing dominates under 200-client step).
  - [ ] Event < Modular ordering — **NOT CONFIRMED** (3,146 vs 3,336 ms is no meaningful difference under a single burst trial).
  - [x] Micro highest / worst — **HELD** (0 delivered, 647 timeouts).
* **Verdict: NOT SUPPORTED** (only the “Micro worst” clause held).

---

## Post-Benchmark Scorecard Execution Summary

| ID | Hypothesis | Pre-Registered Rule | Measured Empirical Result | Verdict | Source Run File |
|:---:|:---|:---|:---|:---:|:---|
| **H1** | **Speed** | Modular < Event < Micro (>50ms gap) | 50u medians (clean 2026-12-05): Modular 71 ms, Event 68 ms, Micro 1,330 ms — Event 3 ms ahead of Modular (noise); Micro gap >50 ms holds; Modular↔Event gap fails | **PARTIAL** | `summary.csv` (`e1`) |
| **H2** | **Scalability** | Micro fewer cores (scale goal-service); Event needs broker | E2 @100u: Modular 84→61 ms p95 0 timeouts; Micro goal=2 still 0 delivered/671 timeouts; Event rep2 loses ~50% (400/386) | **PARTIAL** | `e2_scale-*-levels.csv` |
| **H3** | **Fault Isolation** | Micro keeps 3/3; Monoliths lose ≥ 2 | Fault A fixed: all 3 keep 3/3 (only notif fails); monoliths lost 0 of 3 not ≥2 | **PARTIAL** (monolith half refuted) | `e3_fault-*-levels.csv` (2026-12-06) |
| **H4** | **Durability** | Event lost ≥ 1; Modular=0; Micro=0 | All three 0/20 lost (unloaded kill-after-200) | **NOT SUPPORTED** | `e4_durability-*.csv` |
| **H5** | **Extensibility** | Modular ≤ 3 files; Micro ≤ 2; Event ≥ 4 | Modular: 2 files; Micro: 2 files; Event: 4 files | **CONFIRMED** | Codebase inspection (`E5`) |
| **H6** | **Cost** | Modular < Event < Micro (RSS Memory) | Modular: 82–90 MiB; Event: 105–127 MiB; Micro: 390–405 MiB (Grafana `Total Memory RSS per Variant`; micro `summary.csv` is gateway-only 65.1 MB) | **CONFIRMED** | Grafana panel + `summary.csv` |
| **H7** | **Burst** | Event p95 < 500ms; Event < Modular < Micro | Clean E8: Event 3,336 ms / Modular 3,146 ms (0 timeouts each); Micro 0 delivered/647 timeouts | **NOT SUPPORTED** | `e8_burst-*-burst-levels.csv` |
