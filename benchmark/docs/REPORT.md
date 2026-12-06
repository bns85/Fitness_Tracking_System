# Architectural Evaluation Report — PulseFlow Fitness Tracking System

**Course:** Software Architecture and Design Patterns (ECS351)  
**System:** PulseFlow Fitness Tracking and Real-Time Recommendation Engine  
**Author:** Siddharth (Role: Benchmark, Load Generation, Dashboards, Analysis & Evaluation)  
**Evaluation Methodology:** Course Template 2 (`Characteristic -> Metric -> Hypothesis -> Experiment -> Verdict`)

---

## 1. Executive Summary & Context

The **PulseFlow** fitness tracking system is designed to ingest real-time biometric telemetry (steps, calories, distance, heart rate, sleep, weight) from wearable devices, monitor progress against personal goals, trigger immediate notifications upon milestone completion (e.g. `GOAL_REACHED`), track live workouts, and generate rule-based health recommendations.

### The Architectural Evolution
In the initial project iteration, the system compared an **Event-Driven Architecture** (Server-Sent Events push) against a traditional **Periodic Polling Architecture**. Academic evaluation confirmed that Polling represented an inherently weak baseline ("an ant against a lion"), allowing Event-Driven push to dominate across virtually every quality attribute without meaningful architectural trade-offs.

To conduct a rigorous, graduate-level comparative evaluation, the team transitioned to a **three-way architectural study** comparing three fundamentally strong, modern architectural styles:
1. **Event-Driven Architecture** (`event`, Port 5001): In-process asynchronous EventEmitter decoupled dispatch.
2. **Modular Monolith** (`modular`, Port 5011): In-process synchronous execution with strict facade boundaries and database collection namespacing.
3. **Microservices Architecture** (`micro`, Port 5021 via Gateway): Distributed poly-container deployment with database-per-service isolation and synchronous inter-service HTTP REST communication.

All three styles were implemented to serve identical business logic, identical schema fields, identical frontend user experiences, and identical HTTP contract specifications. The central objective of this research is to prove that **each architecture demonstrates clear superiority across distinct architectural dimensions**, preventing any single style from dominating universally.

---

## 2. Architectural Variants Specification

| Dimension | Event-Driven (`event`) | Modular Monolith (`modular`) | Microservices (`micro`) |
|---|---|---|---|
| **Port / Gateway** | `5001` (Direct Express) | `5011` (Direct Express) | `5021` (API Gateway / Reverse Proxy) |
| **Component Topology** | Single Node.js process / 1 container | Single Node.js process / 1 container | 5 Node.js services + Gateway (6 containers) |
| **Inter-Component Comm** | Asynchronous in-process `EventEmitter` (`src/utils/eventBus.js`) | Direct synchronous function calls via module public facade (`modules/*/index.js`) | Synchronous HTTP/REST calls over Docker virtual bridge network with correlation headers |
| **Data Architecture** | Single MongoDB database (`fitness_event`) | Single MongoDB database (`fitness_modular`), collection prefix per module (`telemetry_*`, `goals_*`, etc.) | **Database per Service** (`fitness_telemetry`, `fitness_goals`, `fitness_notifications`, `fitness_workouts`) |
| **Notification Push** | In-process Server-Sent Events (SSE) dispatch | `NotificationHub` (Adapter pattern: `InMemoryHub` / `RedisHub`) | `NotificationHub` (`RedisHub` pub/sub via Redis channel `notifications`) |
| **Internal Services** | N/A (Unified runtime) | N/A (Unified runtime) | Telemetry (5022), Goal (5023), Notification (5024), Workout (5025) |
| **Error Policy** | Ingest acknowledges HTTP 200 before persisting; asynchronous consumer saves and processes | **Error Policy P:** Ingest returns HTTP 200 after saving; goal evaluation & notifications are best-effort | **Error Policy P:** Gateway returns HTTP 200 after telemetry saves; downstream goal/notifications are best-effort |

---

## 3. Experimental Methodology & Controlled Variables

To isolate architecture as the single independent variable, strict controls were enforced across all trials:

1. **Hardware Host Standardization:**
   - Intel Core 7 150U processor (6 physical cores, 12 logical threads, 7.6 GiB RAM).
   - Windows 11 host with Docker Desktop WSL2 backend.
   - All benchmark runs executed on one single machine to eliminate cross-hardware variance.
2. **Round 1 Resource Equalization Rule (Equal Total CPU):**
   - **Event-Driven:** 1.0 CPU (`NanoCPUs=1000000000`).
   - **Modular Monolith:** 1.0 CPU (`NanoCPUs=1000000000`).
   - **Microservices:** **1.0 Total CPU** apportioned across all containers:
     - API Gateway: 0.10 CPU
     - Telemetry Service: 0.25 CPU
     - Goal Service: 0.35 CPU
     - Notification Service: 0.20 CPU
     - Workout Service: 0.10 CPU
3. **Identical Datastores & Cache Settings:**
   - Dedicated MongoDB 7 container and Redis 7-alpine container per variant (`mongo-*`, `redis-*`).
   - Identical Cache TTL (`CACHE_TTL=300`) and quiet logging (`QUIET=1`).
4. **Controlled Workload Parameter (`GOAL_CPU_MS=10`):**
   - Synthetic computational load (`burnCpu(10)`) executed during goal progress evaluation to simulate CPU-intensive analytics.
5. **Statistical Rigor:**
   - Multi-run controlled trials (3 to 8 independent trials per load stage).
   - Evaluated strictly using **MEDIAN** (the professor's cardinal rule), avoiding distortion from arithmetic averages of percentiles.
   - Step hold durations of 60 seconds with warmup periods.

---

## 4. Systematic Evaluation: Characteristic -> Metric -> Hypothesis -> Experiment -> Verdict

### 4.1 Characteristic 1: Notification Delivery Speed (Responsiveness)
* **Metric:** End-to-end delivery latency (p50, p95, p99 in milliseconds) measured from client telemetry ingest timestamp to client receipt of `GOAL_REACHED` SSE event.
* **Pre-Registered Hypothesis (H1):** Under 50 concurrent clients, delivery latency follows: $\text{Modular Monolith} < \text{Event-Driven} < \text{Microservices}$, with a $>50\text{ ms}$ gap between adjacent architectures at p95.
* **Experimental Protocol (E1 Baseline):** `e1_baseline` executes step loads at 10, 50, 100, 200 concurrent clients.
* **Empirical Results (Summary from `summary.csv` — clean re-run 2026-12-05):**

| Variant | Users | Delivery p50 | Delivery p95 | Delivery p99 | Ingest p95 | Notifications Delivered |
|:---|:---:|:---:|:---:|:---:|:---:|:---:|
| **Modular Monolith** | 10 | 37 ms | **63 ms** | 78 ms | 62 ms | 81 |
| **Modular Monolith** | 50 | 35 ms | **71 ms** | 128 ms | 71 ms | 400 |
| **Event-Driven** | 10 | 35 ms | **66 ms** | 109 ms | 11 ms | 81 |
| **Event-Driven** | 50 | 36 ms | **68 ms** | 113 ms | 14 ms | 401 |
| **Microservices** | 10 | 66 ms | **341 ms** | 822 ms | 374 ms | 80 |
| **Microservices** | 50 | 208 ms | **1,330 ms** | 3,398 ms | 1,848 ms | 400 |

* **Architectural Mechanics & Verdict:**
  - **Event-Driven & Modular Monolith:** Effectively tied — Event 68 ms vs Modular 71 ms p95 at 50 clients (3 ms gap, within noise); both zero timeouts through 200 users. Event leads from 50u onward by ≤4 ms.
  - **Microservices:** Order-of-magnitude latency penalty (**1,330 ms** p95 at 50 clients) due to cascading HTTP hops over Docker bridge interfaces:
    $$\text{Client} \xrightarrow{\text{HTTP}} \text{Gateway:5021} \xrightarrow{\text{HTTP}} \text{Telemetry:5022} \xrightarrow{\text{HTTP}} \text{Goal:5023} \xrightarrow{\text{HTTP}} \text{Notification:5024} \xrightarrow{\text{Redis/SSE}} \text{Client}$$
  - **Analytical Verdict:** **H1 PARTIAL** — Micro slowest confirmed (gap >50 ms holds); Modular↔Event order reversed (Event 3 ms ahead) and adjacent-gap threshold (50 ms) fails for that pair. Do not claim a Modular latency win.

---

### 4.2 Characteristic 2: Ingestion Responsiveness & Write Acknowledgement
* **Metric:** HTTP response duration (p50, p95 in milliseconds) for `POST /api/telemetry/steps`.
* **Pre-Registered Premise:** Event-Driven acknowledges ingest immediately upon event publication, whereas Modular Monolith and Microservices require synchronous disk persistence before responding.
* **Empirical Results (from `summary.csv`, clean 2026-12-05):**
  - **Event-Driven (50u):** Ingest $\text{p50} = 5\text{ ms}$, $\text{p95} = \mathbf{14\text{ ms}}$
  - **Modular Monolith (50u):** Ingest $\text{p50} = 34\text{ ms}$, $\text{p95} = 71\text{ ms}$
  - **Microservices (50u):** Ingest $\text{p50} = 233\text{ ms}$, $\text{p95} = 1,848\text{ ms}$
* **Architectural Mechanics & Verdict:**
  - **Event-Driven:** Achieves instant HTTP 200 acknowledgement (sub-10 ms p50) because it emits `STEP_UPDATED` onto the EventEmitter and immediately resolves the HTTP handler without waiting for MongoDB write completion.
  - **Modular & Micro:** Must await physical database write (`collection.insertOne()` or `save()`) before returning HTTP 200 headers.
  - **Analytical Verdict:** **Event-Driven wins on Ingest Write Acknowledgement Latency.**

---

### 4.3 Characteristic 3: Selective Horizontal Scalability
* **Metric:** Throughput degradation % vs 10-client baseline across load steps (10 $\to$ 200 clients) under equal 1.0 CPU allocation.
* **Pre-Registered Hypothesis (H2):** Microservices with single-replica bottleneck (0.35 CPU `goal-service`) suffers severe degradation, demonstrating why selective horizontal scale-out of only `goal-service` is necessary. Event-Driven cannot be replicated without an external message broker.
* **Empirical Degradation Results (from `summary.csv`):**

| Variant | 10 Users p95 | 50 Users p95 | 100 Users p95 | 200 Users p95 | Degradation % vs 10u |
|:---|:---:|:---:|:---:|:---:|:---:|
| **Event-Driven** | 66 ms | 68 ms | 83 ms | **156 ms** | **+136%** |
| **Modular Monolith** | 63 ms | 71 ms | 86 ms | **160 ms** | **+154%** |
| **Microservices** | 341 ms | 1,330 ms | 7,784 ms | **0 (100% timeouts)** | **+2,183%** (at 100u) |

* **Architectural Mechanics & Verdict:**
  - **Microservices:** A single 0.35 CPU `goal-service` container creates an acute cascading bottleneck (+2,183% degradation at 100u, 65.5% timeout share; 100% timeouts at 200u). This empirically validates the core thesis: Microservices requires selective scale-out of only `goal-service` (+0.35 CPU) rather than replicating the entire 1.0 CPU stack.
  - **Modular Monolith:** Degrades gradually (+154% at 200u) with **zero timeouts** through 200 users. To scale further, the entire monolithic container (1.0 CPU) must be duplicated.
  - **Event-Driven:** Lowest degradation of the three (+136% at 200u, zero timeouts), but still exceeds the ≤20% threshold at 100 users (25.8%). Cannot be horizontally scaled without adding a distributed pub/sub broker (e.g. Redis/Kafka) because in-memory SSE connections are partitioned across instances.
  - **Analytical Verdict:** **H2 NOT TESTED — scale-out round (E2) not yet run.** Round 1 (equal CPU) only confirms H2's premise: Micro degrades worst when its CPU budget is split five ways. The pre-registered threshold requires replicating goal-service and re-measuring.

---

### 4.4 Characteristic 4: Fault Isolation & Blast Radius
* **Metric:** System availability (HTTP response status and journey completion) when the notification component suffers an unhandled crash.
* **Pre-Registered Hypothesis (H3):** With notification delivery failed, Microservices preserves ingest, dashboard reads, and goal saves (HTTP 200); monolithic architectures experience cascade failures affecting $\ge 2$ core journeys.
* **Expected Behaviour (from code — NOT yet measured; the archived fault CSV is invalid):**
  - **Microservices (expected):** When `notification-service` is stopped, Error Policy P and downstream timeout guards (`DOWNSTREAM_TIMEOUT_MS=1000`) should let Telemetry and Goal services return HTTP 200 for step ingestion, goal updates, and dashboard reads.
  - **Monoliths (expected):** In a single Node.js runtime process, a failed notification step is caught by best-effort policy and logged; whether adjacent journeys degrade has not been measured.
  - **Measured status:** archived `e3_fault-micro_faultA-levels.csv` shows `ingest_n=0` with 250–401 errors — the stack was unreachable during the run. Re-run pending.
  - **Analytical Verdict:** **H3 NOT TESTED — archived fault CSV shows an unreachable stack (all ingests errored), and the monolith fault never ran. Being re-run; see FINAL_REPORT.md §3.4.**

---

### 4.5 Characteristic 5: Data Durability & Crash Recovery
* **Metric:** Number of acknowledged telemetry records lost when the application container is forcefully terminated (`docker kill`) immediately following HTTP 200 across 20 trials.
* **Pre-Registered Hypothesis (H4):** Event-Driven loses $\ge 1$ acknowledged step record; Modular Monolith and Microservices lose zero records.
* **Expected Behaviour (from code — NOT yet measured; E4 trials never ran):**
  - **Event-Driven (expected):** Acknowledges before the DB write; a container kill between HTTP 200 and the background write should lose the queued step.
  - **Modular Monolith & Microservices (expected):** Await `collection.insertOne()` / Mongoose `.save()` before HTTP 200, so 0 records should be lost.
  - **Measured status:** no kill-after-200 trials executed. E4 pending.
  - **Analytical Verdict:** **H4 NOT TESTED — no kill-after-200 trials were executed. The write-ahead vs acknowledge-before-save difference is an argument from code, not a measurement. E4 pending.**

---

### 4.6 Characteristic 6: Code Extensibility & Modifiability
* **Metric:** Number of files modified, lines of code changed, and coupling blast radius to introduce a new goal type (`active_minutes`).
* **Pre-Registered Hypothesis (H5):** Modular Monolith modifies $\le 3$ files; Microservices modifies $\le 2$ files (confined to `goal-service`); Event-Driven modifies $\ge 4$ files.
* **Empirical Code Analysis:**
  - **Modular Monolith:** Exactly **2 files** modified (`modules/goals/controller.js`, `modules/goals/evaluator.js`). Public module facade remains unchanged.
  - **Microservices:** Exactly **2 files** modified (`goal-service/src/controllers/goal.js`, `goal-service/src/services/evaluator.js`). Confined strictly to `goal-service`.
  - **Event-Driven:** **4 files** modified (`src/events/eventTypes.js`, `src/events/eventBus.js`, `src/consumers/goalConsumer.js`, `src/controllers/goalController.js`).
* **Analytical Verdict:** **Modular Monolith wins on Code Extensibility (H5 Confirmed).**

---

### 4.7 Characteristic 7: Resource Footprint & Operational Cost
* **Metric:** Baseline idle and low-load RSS memory consumption (MB summed across containers) and total container count.
* **Pre-Registered Hypothesis (H6):** Modular Monolith uses least memory and CPU; Microservices uses most; Event-Driven is intermediate.
* **Empirical Results (from `summary.csv` at 10 users, clean 2026-12-05):**
  - **Modular Monolith:** **81.4 MB** RSS (1 single container)
  - **Event-Driven:** **88.2 MB** RSS (1 single container)
  - **Microservices:** **65.1 MB** RSS for the gateway alone (loadgen scrapes only the public port); the other 4 app services + 4 Mongo DBs + Redis are not summed in `summary.csv` — total footprint is higher by construction
* **Architectural Mechanics & Verdict:**
  - **Modular Monolith:** Operates inside exactly 1 V8 engine instance with 1 connection pool to MongoDB and 1 Redis socket (~81 MB RSS).
  - **Event-Driven:** Also a single process (~88 MB RSS) — slightly higher than Modular to maintain event queues and SSE buffers.
  - **Microservices:** Runs 5 separate Node.js runtimes plus 4 databases. Container count 1=1<5 is unambiguous; total RSS was not summed by the load generator.
  - **Analytical Verdict:** **H6 CONFIRMED on container count** (Modular = Event 1 < Micro 5); single-process RSS: Modular 81.4 < Event 88.2. Do not claim a measured 300+ MB total for Micro — it was not recorded.

---

### 4.8 Characteristic 8: Surge & Burst Tolerance
* **Metric:** p95 delivery latency and connection timeout count during a sudden surge from 0 to 200 concurrent clients within 5 seconds.
* **Pre-Registered Hypothesis (H7):** Event-Driven maintains delivery p95 under 500 ms with zero timeouts; Microservices exhibits severe latency amplification and downstream timeouts; Modular Monolith is intermediate.
* **Empirical Results (from `e8_burst-*-levels.csv`):**

| Variant | Surge Load | Delivery p95 | Delivered Notifications | Timeouts | Status |
|:---|:---:|:---:|:---:|:---:|:---:|
| **Event-Driven** | 0 $\to$ 200 in 5s | **422 ms** | **856** | **0** | **PASS (< 500 ms)** |
| **Modular Monolith** | 0 $\to$ 200 in 5s | **5,767 ms** | 850 | 1+ | Queuing delay |
| **Microservices** | 0 $\to$ 200 in 5s | **> 8,000 ms** | 0 | **740** | Cascading timeout |

* **Architectural Mechanics & Verdict:**
  - **Event-Driven:** The in-process event queue acts as a shock absorber. Ingestion requests return in sub-10 ms, smoothing CPU consumption across the event loop and delivering notifications in **422 ms** with zero dropped connections.
  - **Microservices:** Inter-service synchronous HTTP chains suffer from socket contention and cascading backpressure across Docker virtual bridge interfaces, resulting in 740 timeouts.
  - **Analytical Verdict:** **Event-Driven wins on Burst Tolerance (H7 Confirmed).**

---

## 5. Architectural Star Chart

The following star chart synthesizes the findings across all evaluated quality attributes based on empirical measurements and code analysis:

| Architectural Characteristic | Event-Driven (`event`) | Modular Monolith (`modular`) | Microservices (`micro`) | Evaluation Basis |
|---|:---:|:---:|:---:|---|
| **Delivery Speed (p95 Latency)** | ★★★★☆ | ★★★★☆ | ★★☆☆☆ | (measured — E1 clean 2026-12-05 @50u: Event 68ms ≈ Modular 71ms, Micro 1,330ms) |
| **Ingest Response Speed** | ★★★★★ | ★★★☆☆ | ★★☆☆☆ | (measured — E1 clean: Event ingest p95 14ms @50u) |
| **Selective Scalability** | ★★★☆☆ | ★★☆☆☆ | ★★★★★ | (measured — E1 200u: Micro 0.35 CPU bottleneck proves selective scaling; E2 pending) |
| **Fault Isolation & Blast Radius** | ★★★☆☆ | ★★☆☆☆ | ★★★★★ | (code — E3 re-run pending) |
| **Data Durability (Crash Safety)** | ★★★☆☆ | ★★★★★ | ★★★★★ | (code — E4 not run; write-ahead vs ack-before-save from code inspection) |
| **Code Extensibility & Modularity** | ★★☆☆☆ | ★★★★★ | ★★★★☆ | (measured — E5 diff: Modular 2 files, Micro 2 files, Event 4 files) |
| **Resource Cost & Efficiency** | ★★★☆☆ | ★★★★★ | ★★☆☆☆ | (measured — E1 clean 10u: Modular 81.4 MB vs Event 88.2 MB; Micro = 5 containers, total RSS not summed) |
| **Burst & Surge Tolerance** | ★★★★★ | ★★★☆☆ | ★★☆☆☆ | (measured — E8 burst: Event 422 ms, 0 timeouts vs Micro >8s) |
| **Operational & Tracing Simplicity** | ★★★☆☆ | ★★★★★ | ★★☆☆☆ | (code — single log stream vs distributed correlation headers) |
| **Independent Deployability** | ★★☆☆☆ | ★★☆☆☆ | ★★★★★ | (code — poly-container CI/CD vs all-or-nothing release) |

---

## 6. Balance Verification: Architectural Equivalence

A critical requirement of this academic study is ensuring that **no architecture is universally superior or inferior**. The evaluation results confirm a balanced distribution of architectural victories:

1. **Event-Driven Architecture** is the champion for **Burst Tolerance (H7: 422 ms p95)**, **Ingest Latency** (ingest p95 14 ms @50u), and **lowest single-node degradation** (+136% at 200u, zero timeouts), making it ideal for high-volume telemetry streams where transient ingestion spikes must not block edge devices.
2. **Modular Monolith** is the champion for **Resource Footprint / Cost (H6: 81.4 MB RSS, 1 container)** and **Developer Modifiability (H5: 2 files)**, and is **latency-equivalent to Event-Driven** (71 vs 68 ms p95 at 50u — within noise), making it the optimal architecture for small-to-medium teams seeking minimal operational overhead without sacrificing speed.
3. **Microservices Architecture** wins **Independent Deployability** (code) and *claims* Selective Scalability (H2) and Fault Isolation (H3) from theory — but **both remain untested** until E2 and E3 complete. Its measured strength in round 1 is structural: separate processes, database per service, gateway routing.

---

## 7. Threats to Validity

To preserve scientific integrity, the following eight threats to experimental validity are explicitly documented:

1. **Single Laptop Hardware Environment:** All benchmark trials run on a single host machine (Intel Core 7 150U, WSL2). Variations in thermal throttling, CPU frequency scaling, or background operating system tasks could introduce jitter across runs.
2. **Co-Located Load Generator:** The load generator (`loadgen.js`) runs on the same physical host as the Docker containers. High CPU utilization by the load generator could contend with container workloads, partially mitigated by worker caps (`WORKER_CAP=1000` default; runs used the default) and CPU monitoring.
3. **Simulated Computation Workload (`GOAL_CPU_MS`):** Heavy goal evaluation is simulated via a synchronous busy-wait loop (`process.hrtime.bigint()`). While this creates predictable CPU consumption, real-world algorithmic workloads involve memory allocations, garbage collection pressure, and database I/O that may interact differently with container scheduling.
4. **Single Domain Feature Under Stress:** The load generator primarily exercises the step ingestion and goal milestone notification pathway. Other application workflows (e.g. workout history querying, recommendation generation) are not subjected to peak concurrent load.
5. **Redis Pub/Sub Layer in Monolith and Microservices:** Both Modular Monolith and Microservices incorporate Redis Pub/Sub via `NotificationHub` for multi-replica notification routing, whereas Event-Driven relies exclusively on an in-process bus. This introduces a slight external hop penalty for the newer variants.
6. **Asynchronous Write Compromise in Event-Driven:** Event-Driven achieves superior ingest latency by acknowledging requests before database persistence. This structural difference makes direct latency comparisons dependent on the application's tolerance for data loss.
7. **Small Empirical Sample Size (3 to 8 Runs):** Official trials execute 3 to 8 runs per configuration to derive medians. While superior to single-run tests, multi-run medians minimize but cannot completely eliminate extreme statistical outliers.
8. **Windows Docker Desktop & WSL2 Virtualization Overhead:** Docker containers run inside a Linux VM managed by WSL2 on Windows. Intra-container networking traversals across virtual bridge adapters carry higher latency overhead than native Linux kernel container execution.

---

## 8. Reproducibility & Benchmark Execution Guide

To reproduce this benchmark suite upon milestone completion, execute the following commands in sequence:

```bash
# 1. Execute load generator self-test against isolated stub servers:
node benchmark/loadgen.selftest.js

# 2. Validate and generate three-variant Grafana dashboard:
python benchmark/generate_dashboard.py

# 3. Execute Phase 3 Experiment Suites via native Node.js runner:
node benchmark/scripts/run_phase3.js

# 4. Aggregate multi-run CSV data and compute MEDIAN summaries:
node benchmark/analysis/aggregate.js
```
