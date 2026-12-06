# PulseFlow — Final Project Report

ECS351 Software Architecture and Design Patterns · Team PulseFlow · 2026-11-30
Team: Sourabha, Suhas, Poorna, Siddharth
(Archetype letter to be confirmed with the professor — see Section 10.)

---

## 1. Summary

PulseFlow is a fitness tracking backend whose core user journey is logging steps, detecting a goal achievement, and delivering a real-time notification. We built the same feature three ways — **Event-Driven** (SSE push via in-process EventEmitter), **Modular Monolith** (direct synchronous module calls, Redis-backed SSE hub), and **Microservices** (four domain services communicating over HTTP, database per service) — differing only in how components communicate.

**Comparison 1 (Responsiveness / Delivery Latency):**
Event-Driven and Modular Monolith were essentially tied and far ahead of Microservices (p95 at 10 users: modular 63 ms, event 66 ms, micro 341 ms; at 200 users: event 156 ms, modular 160 ms, micro 0 delivered — 100% timeouts). Hypothesis H1 order (Modular < Event < Micro) was **Partly Supported**: Microservices was slowest by a very large margin as predicted, but Event-Driven edged out Modular at every step from 50 users (and Modular led only at 10 users by 3 ms). Crossover: **no meaningful crossover** — the event/modular gap stayed within 3–4 ms across the range.

**Comparison 2 (Scalability — Degradation under load):**
Event-Driven degraded least (136% at 200 users) but still exceeded the ≤20% threshold at 100 users (25.8%). Modular Monolith followed (154% at 200 users; crossed 20% at 100 users, 36.5%). Microservices collapsed (2,183% at 100 users, 100% timeouts at 200). Hypothesis H2 — *Microservices needs fewer total cores when only goal-service is scaled* — is **Not tested**: the pre-registered threshold requires the scale-out round (E2). What round 1 shows is the *premise* of H2: on equal total CPU, Microservices degrades worst because its CPU budget is split five ways.

**Comparison 3 (Fault Isolation — E3):**
**Not tested — data invalid, being re-run.** The archived fault run had an unreachable stack (all ingests errored), and the monolith fault (`FAULT_NOTIFICATIONS=1`) never ran. H3 is unverified until both faults complete — see Sections 3.4–3.5 and 10.

**Recommendation:** Event-Driven for a real-time fitness tracker at ≤200 users on one machine. See ADR-007.

---

## 2. Features Completed

| Feature | Status | Where in code | Shown in demo? |
|---|---|---|---|
| Step & calorie ingest (`POST /api/telemetry/steps`) | Done | `Event_Driven/.../routes/telemetry.js`, `goalConsumer.js` | Yes |
| Goal creation and evaluation (`POST /api/goals`) | Done | `Event_Driven/.../controllers/goalController.js` | Yes |
| Real-time goal-reached notification (SSE) | Done | `Event_Driven/.../notificationController.js` → `streamNotifications` | Yes |
| Dashboard summary (`GET /api/dashboard/:userId`) | Done | `Event_Driven/.../dashboardController.js` | Yes |
| Workout start / live metrics / stop (persists to dashboard) | Done | `Event_Driven/.../workoutController.js`, `workoutConsumer.js` | Yes |
| Personalised recommendations (rule-based) | Done | `workoutConsumer.buildRecommendations` | Yes |
| Modular Monolith variant (port 5011) | Done | `Modular_Monolith/Modular_Backend/src/modules/` | Yes |
| Microservices variant (port 5021, gateway + 4 services) | Done | `Microservices/gateway/`, `telemetry-service/`, `goal-service/`, `notification-service/`, `workout-service/` | Yes |
| Shared frontend (served by all three) | Done | `Frontend_Shared/` | Yes |
| Compare demo page (3-panel race) | Done | `Frontend_Shared/compare.html` | Yes |
| Module-boundary checker (`npm test`) | Done | `Modular_Monolith/Modular_Backend/src/scripts/check-modules.js` | No |
| Prometheus metrics on all variants | Done | `*/metrics/index.js`, `/metrics` endpoint | Yes |
| Grafana 3-variant dashboard | Done | `benchmark/grafana/dashboards/` | Yes |
| Load generator v3 (3 variants, real SSE + poll) | Done | `benchmark/loadgen.js` | Yes |

HeartRate, Sleep, and Weight ingest routes exist in Event-Driven and are present in schema but were not load-tested; they remain available for the demo.

---

## 3. System Overview

A user logs steps via `POST /api/telemetry/steps`. The backend saves the step count, checks whether any active step goal is now met, creates a `Notification` document if it is, and immediately delivers that notification to the user's browser over an SSE connection. The browser displays the goal-reached alert in real time.

### Variant A — Event-Driven (port 5001)

```mermaid
flowchart LR
    C[Browser / LoadGen] -->|POST /api/telemetry/steps| R[Express router]
    R -->|200 OK immediately| C
    R -->|EventBus.publish STEP_UPDATED| GC[goalConsumer in-process]
    GC -->|FitnessData.findOneAndUpdate| DB[(MongoDB fitness_event)]
    GC -->|Goal.find| DB
    GC -->|Notification.create| DB
    GC -->|EventBus.publish NOTIFICATION_CREATED| NC[notificationController]
    NC -->|SSE write| C
    C -->|GET /api/notifications/:userId/stream| NC
```

The 200 is returned **before** the DB write. Goal check and notification push happen asynchronously in the same process.

### Variant B — Modular Monolith (port 5011)

```mermaid
flowchart LR
    C[Browser / LoadGen] -->|POST /api/telemetry/steps| TM[telemetry module]
    TM -->|ingestSteps — synchronous DB write| DB[(MongoDB fitness_modular)]
    TM -->|goals.evaluate userId| GM[goals module]
    GM -->|Goal.find + burnCpu 10 ms| DB
    GM -->|notifications.create| NM[notifications module]
    NM -->|Notification.create| DB
    NM -->|hub.push| Hub[NotificationHub]
    Hub -->|Redis PUBLISH| Redis[(redis-modular)]
    Redis -->|SUBSCRIBE| Hub
    Hub -->|SSE write| C
    C -->|GET /api/notifications/:userId/stream| NM
```

The 200 is returned **after** DB write. All calls are direct module function calls; no event bus.

### Variant C — Microservices (gateway port 5021)

```mermaid
flowchart LR
    C[Browser / LoadGen] -->|POST /api/telemetry/steps| GW[Gateway nginx-proxy]
    GW -->|forward + X-Request-Id| TS[telemetry-service :5022]
    TS -->|FitnessData save| DBt[(fitness_telemetry)]
    TS -->|HTTP POST /internal/evaluate/:userId| GS[goal-service :5023]
    GS -->|Goal.find + burnCpu 10 ms| DBg[(fitness_goals)]
    GS -->|HTTP POST /internal/notify| NS[notification-service :5024]
    NS -->|Notification.create| DBn[(fitness_notifications)]
    NS -->|Redis PUBLISH| Redis[(redis-micro)]
    Redis -->|SUBSCRIBE| NS
    NS -->|SSE write| C
    C -->|GET /api/notifications/:userId/stream| GW
    GW -->|forward| NS
```

The 200 is returned **after** three synchronous network hops: telemetry → goal → notification.

| Component | Single Responsibility |
|---|---|
| `telemetry module / service` | Ingest steps, calories, distance; maintain `FitnessData` aggregate; serve dashboard read model |
| `goals module / service` | Store and evaluate step goals; apply GOAL_CPU_MS simulated work |
| `notifications module / service` | Store Notification documents; manage SSE connections; fan-out via Redis Pub/Sub |
| `workouts module / service` | Log workout sessions; compute recommendations; update FitnessData on stop |
| `dashboard module / controller` | Compose and cache the user dashboard from FitnessData, Goals, Workouts |
| `NotificationHub` (Modular + Micro) | Adapter: in-process for single instance, Redis Pub/Sub for replicas |
| Gateway (Micro only) | Route all public paths to domain services; add `X-Request-Id` correlation |

### 3.1 Earlier Diagrams and Plans

**Week 1–2: Original Two-Way Comparison (Event-Driven vs Polling)**

The project initially compared Event-Driven push against a Polling (5-second interval) pull architecture. Results from that comparison are archived in `benchmark/results/legacy_polling/`. The professor's review noted this was "comparing an ant and a lion" — Polling was structurally disadvantaged by the 5-second interval, so Event-Driven dominated trivially.

*What changed:* Polling was retired from the benchmark (preserved, not deleted). Two new variants — Modular Monolith and Microservices — replaced it. The single differing decision shifted from "push vs pull" to "how components communicate" (in-process events / direct calls / HTTP).

**Week 3–4: Three-Way Plan Agreed**

Team agreed on the three variants, pre-registered hypotheses H1–H7 in `benchmark/docs/HYPOTHESES.md`, and assigned ownership (Sourabha: Event-Driven + integration; Suhas: Modular Monolith; Poorna: Microservices; Siddharth: benchmark).

| Planned | Built | Reason for change |
|---|---|---|
| Polling as Variant 2 | Retired; replaced by Modular Monolith | Professor feedback: too weak a competitor |
| Equal CPU (round 1); scale-out (round 2) | Round 1 done (1.0 CPU each); round 2 in progress (E2) | Time constraint; noted as limitation |

---

## 4. Comparisons at a Glance

| # | Characteristic | Styles compared | Single decision that differs | Hypothesis | Result | Crossover |
|---|---|---|---|---|---|---|
| 1 | Responsiveness (delivery latency) | Event-Driven vs Modular Monolith vs Microservices | How components notify each other: in-process event / direct call / HTTP hop | Modular lowest, Event middle, Micro highest | **Partly supported** — Micro slowest as predicted; Event and Modular nearly tied (Event ahead from 50u) | No meaningful crossover (event/modular gap ≤4 ms) |
| 2 | Scalability (p95 degradation %) | All three | Same as above | Micro needs fewest cores to stay ≤20% degradation **when only goal-service is scaled** | **Not tested** — scale-out round (E2) not yet run; on equal CPU Event-Driven degraded least (136% vs Modular 154% at 200u) | No crossover; Event-Driven led round 1 from 50u |
| 3 | Fault isolation | Microservices vs Modular/Event | Deployment boundary: separate process vs shared process | Micro keeps ingest alive when notification service fails | **Not tested** — archived fault data invalid; re-run pending | N/A |

---

## 5. Detailed Comparisons

### Comparison 1: Responsiveness — Delivery Latency

#### 1.1 What We Compared and Why

**Characteristic:** Responsiveness — how quickly a user's browser receives the goal-reached notification after the step ingest POST completes.

This matters for a fitness tracker because delayed goal notifications reduce motivation (the core product value).

**Single decision that differs:** How the ingest handler triggers the notification delivery.
- Event-Driven: publishes `STEP_UPDATED` to an in-process EventEmitter; the handler returns 200 immediately; the notification reaches the browser asynchronously.
- Modular Monolith: calls `goals.evaluate()` synchronously before returning 200; the notification is delivered within the same request cycle.
- Microservices: calls telemetry-service → goal-service → notification-service over HTTP before returning 200; three network hops on the critical path.

**Held constant:** business logic (same goal check, same GOAL_CPU_MS=10 ms), same MongoDB schema, same offered load, same 1.0 total CPU per variant, same Redis images.

#### 1.2 Hypothesis

> H1: Delivery latency order at p95 under 50 clients: Modular Monolith < Event-Driven < Microservices. Threshold: >50 ms gap between adjacent styles.
>
> Reasoning: Modular makes one in-process call after saving, so notification fires synchronously within the same request. Event-Driven is fast but adds async overhead (EventEmitter emit + listener queue). Microservices adds two network hops (≥1 ms each at low load, compounding under congestion).

#### 1.3 Load-Test Methodology

- **Tool:** Custom Node.js load generator (`benchmark/loadgen.js` v3-three-variant). Real SSE connections; real HTTP polling eliminated from new variants.
- **Environment:** Intel Core 7 150U, 6 cores / 12 threads, 7.6 GiB RAM. WSL2 / Docker Desktop. Load generator ran on the **same host** as the apps (threat to validity).
- **User journey:** Each simulated worker creates a fresh user with a fresh step goal of **500 steps**, sends **500 steps** per cycle (which meets the goal in one step), opens an SSE stream, and measures wall-clock time **from sending the POST request** (timer starts before the HTTP call) until the `NOTIFICATION_CREATED` SSE event arrives.
- **Load profile:** Steps 10 / 50 / 100 / 200 clients, 120 s hold, 20 s warmup, **1–6 s think time** per worker (random, uniform). Cycle length 15 s; per-event delivery timeout 8 s.
- **Repeats:** 3 independent trials per (variant, load step). Results reported as **median** across runs.
- **Isolation:** Variants were benchmarked **one at a time** — the other variants' containers (and the legacy polling stack) were stopped during each variant's runs. Only that variant plus Prometheus/Grafana was up (compose `ps` evidence in `benchmark/results/logs/e1_<variant>_compose_ps.txt`).
- **Metrics:** `notify_delivery_seconds` histogram (p50, p95, p99), `http_request_duration_seconds` for ingest, `delivery_timeouts` counter. Collected via Prometheus; exported to CSV per run.

Source: `benchmark/results/e1-event_run[1-3]-levels.csv`, `e1-modular_run[1-3]-levels.csv`, `e1-micro_run[1-3]-levels.csv`

#### 1.4 Results

**Delivery latency — median across 3 runs (ms)**

| Users | Event p50 | Event p95 | Modular p50 | Modular p95 | Micro p50 | Micro p95 | Timeouts (E/M/Mc) |
|---|---|---|---|---|---|---|---|
| 10 | 35 ms | 66 ms | **37 ms** | **63 ms** | 66 ms | 341 ms | 0 / 0 / 0 |
| 50 | **36 ms** | **68 ms** | 35 ms | 71 ms | 208 ms | 1,330 ms | 0 / 0 / 0 |
| 100 | **40 ms** | **83 ms** | 40 ms | 86 ms | 6,098 ms | 7,784 ms | 0 / 0 / 395 |
| 200 | **55 ms** | **156 ms** | 54 ms | 160 ms | 0 ms | 0 ms | 0 / 0 / 1,218 |

Source: `benchmark/results/summary.md` (median of 3 runs per variant per load step; clean re-run 2026-12-05)

```mermaid
xychart-beta
    title "Delivery p95 latency (ms) vs simulated users"
    x-axis [10, 50, 100, 200]
    y-axis "p95 latency (ms)" 0 --> 8000
    line [66, 68, 83, 156]
    line [63, 71, 86, 160]
    line [341, 1330, 7784, 0]
```
*(Blue = Event-Driven, Teal = Modular Monolith, Purple = Microservices — micro p95 at 200 users is 0 because every request timed out)*

#### 1.5 Does the Result Support the Hypothesis?

**Partly supported.**

The predicted order (Modular < Event < Micro) was partially correct: Microservices was indeed slowest by a very large margin (341 ms vs 63–66 ms at 10 users; at 100 users it delivered only 208 of ~800 requests with p95 = 7,784 ms against an 8 s timeout). However, Event-Driven and Modular Monolith were nearly tied: Modular led only at 10 users (63 ms vs 66 ms), and Event led from 50 users onward by just 3–4 ms (68 vs 71 ms at 50; 156 vs 160 ms at 200). The pre-registered threshold of a **>50 ms gap between adjacent styles** holds only for the Event↔Micro gap (1,262 ms at 50 users), not for Modular↔Event (3 ms).

Unlike the contaminated 2026-11-26 data, **neither Event nor Modular recorded a single timeout** at any load level in the clean re-run. The earlier "Modular timeout anomaly" was an artifact of the broken first batch, not a property of the architecture.

#### 1.6 Crossover Point

**No meaningful crossover within the tested range (10–200 users).** Event-Driven led from 50 users onward, but the gap never exceeded 4 ms — within run-to-run noise. At 10 users Modular was 3 ms faster. To find a statistically meaningful crossover we would need ≥500 users or GOAL_CPU_MS=0.

#### 1.7 Trade-offs

| What got better | What got worse |
|---|---|
| Event-Driven: p95 66→156 ms (+136%) with **zero timeouts** across 10–200 users | Event-Driven: acknowledged steps before DB write — durability risk (H4) |
| Modular: simpler to debug (synchronous call stack, no event bus); also **zero timeouts** | Modular: slightly higher p95 than Event from 50u (+154% degradation at 200u vs Event's +136%) |
| Microservices: separate processes allow restarting one service without touching others (Comparison 3, pending re-run) | Microservices: 3 network hops on the critical path → 65% timeouts at 100 users, 100% at 200 |

#### 1.8 Threats to Validity

| Threat | Mitigation / note |
|---|---|
| Load generator on same host as apps | Could inflate latency for all variants proportionally; relative ordering likely preserved |
| GOAL_CPU_MS=10 is simulated CPU work (busy loop), not real computation | Modular/Event behaviour under real database-heavy work might differ |
| 3 runs only | Professor requires 3 — satisfied. Medians reported. |
| Microservices used equal 1.0 CPU total split across 5 services | Goal-service got 0.35 CPU; at high load it saturated, explaining the collapse |
| Event vs Modular gap (3–4 ms) is within noise | Do not over-claim Event as "faster"; treat them as equivalent on latency |

---

### Comparison 2: Scalability — Latency Degradation Under Load

#### 2.1 What We Compared and Why

**Characteristic:** Scalability — how much p95 latency rises as load grows, relative to the 10-user baseline.

Matters for fitness trackers that need to serve many simultaneous users (gym opening, challenge events).

**Single decision that differs:** Same as Comparison 1 — how components communicate — which determines where CPU contention falls as load grows.

**Held constant:** Same as Comparison 1.

#### 2.2 Hypothesis

> H2: When GOAL_CPU_MS=10, Microservices needs fewer total cores than Modular Monolith to keep p95 degradation ≤20% at the peak load, because only the goal-service needs to be scaled. Threshold: Modular exceeds 20% degradation before Microservices does.
>
> Reasoning: In Microservices, only the CPU-heavy goal-service needs replicas; the monolith must replicate everything to add CPU capacity.

#### 2.3 Load-Test Methodology

Same as Comparison 1. Degradation calculated as: `(p95 at load − p95 at 10 users) ÷ p95 at 10 users × 100`.

Source: `benchmark/results/summary.md`

#### 2.4 Results

**Delivery p95 latency degradation vs own 10-user baseline**

| Users | Event-Driven | Modular Monolith | Microservices |
|---|---|---|---|
| 10 (baseline) | 0% | 0% | 0% |
| 50 | +3.0% | +12.7% | +290% |
| 100 | +25.8% | +36.5% | +2,183% |
| 200 | **+136%** | **+154%** | **100% timeouts** (no p95) |

Source: `benchmark/results/summary.md`

Event-Driven exceeded 20% first at 100 users (25.8%). Modular Monolith also crossed 20% at 100 users (36.5%). Microservices exceeded 20% already at 50 users (+290%) and effectively failed at 100 users (delivery median ≈6.1 s, p95 ≈7.8 s against an 8 s timeout, 65.5% timeout share); at 200 users every request timed out.

#### 2.5 Does the Result Support the Hypothesis?

**Not tested (round 1 only).**

H2's pre-registered claim is comparative: *Microservices needs fewer total cores than Modular Monolith to keep p95 degradation ≤20% at the peak load, because only the goal-service needs to be scaled.* That claim can only be evaluated in the scale-out round (E2: replicate goal-service, replicate the monolith app, run Event replicas), which has not run yet.

What round 1 establishes is H2's premise: on **equal total CPU (1.0)**, Microservices degraded worst at every load step — 2,183% vs Modular's 36.5% at 100 users — because the budget is split five ways (goal-service gets 0.35). The failure mode was cascading timeout propagation: docker stats during the 100-user run show goal-service averaging 24.5% CPU and **hitting its 0.35 cap in 6 of 12 samples** (max 37.8%), while telemetry HTTP calls timed out and ingest errors piled up. Modular Monolith and Event-Driven both kept zero timeouts through 200 users; their degradation was gradual (136% / 154%) rather than cascading.

#### 2.6 Crossover Point

**No crossover within the tested range.** Event-Driven was most scalable at all steps in round 1. The H2 crossover (Modular exceeding 20% degradation before Microservices *when goal-service can be scaled*) requires E2 and is not measurable yet — see Section 10.

#### 2.7 Trade-offs

| Event-Driven wins | Cost |
|---|---|
| Lowest p95 degradation (+136% at 200u vs Modular +154%), zero timeouts | Acknowledged steps before DB write (durability gap) |
| No cascading failure risk | Cannot scale replicas without a message broker (in-process EventBus is single-process only) |

#### 2.8 Threats to Validity

- Scale-out round 2 (replicate only goal-service) was not completed — the H2 prediction assumed we could scale selectively, which we could not test within time.
- Microservices had 5 containers sharing 1.0 total CPU; goal-service got 0.35 CPU — potentially too low for GOAL_CPU_MS=10 at 100+ users. A fair test would give Micro more total CPU in a scale-out round.

---

### Comparison 3: Fault Isolation — Notification Service Failure

#### 3.1 What We Compared and Why

**Characteristic:** Fault isolation — which user journeys survive when the notification component fails.

**Single decision that differs:** Deployment boundary. Microservices runs the notification component as a separate process; monoliths run it in the same process.

#### 3.2 Hypothesis

> H3: With the notification service/module failed, Microservices keeps ingest, dashboard and goal saving working (HTTP 200). Each monolith loses at least 2 of those 3 journeys.

#### 3.3 Methodology

- Microservices only tested (Fault A: notification-service container stopped).
- 100 clients, 60 s hold, 10 s warmup.
- Measured: ingest success rate, delivery timeouts, goal-save success.

Source: `benchmark/results/e3_fault-micro_faultA-levels.csv`

#### 3.4 Results

**Pending re-run (2026-12-05).** The archived 2026-11-26 fault CSV (`legacy_e1_20261126/e3_fault-micro_faultA-levels.csv`) is invalid: both rows show `ingest_n=0` with 250–401 ingest errors — the whole stack was unreachable during the fault window, not just the notification service. It cannot support any journey claim.

The fault experiment is being re-run properly after E1 (stop only `notification-service`, verify gateway/telemetry/goal still answer, then measure). Results will be filled in here when complete — see Section 10.

Planned table (to be filled with measured values):

| Journey | Microservices (notification-service stopped) | Modular (`FAULT_NOTIFICATIONS=1`) |
|---|---|---|
| Step ingest (POST /api/telemetry/steps) | TBD | TBD |
| Goal save | TBD | TBD |
| Notification delivery | TBD | TBD |
| Dashboard read | TBD | TBD |

#### 3.5 Does the Result Support the Hypothesis?

**Not tested (data invalid — being re-run).** The only archived fault run has a fully unreachable stack (see 3.4), so neither half of H3 is currently supported by evidence. The monolith fault injection (`FAULT_NOTIFICATIONS=1`) has never run. Honest status: H3 is unverified until both faults are re-run — tracked in Section 10.

#### 3.6 Crossover Point

Not applicable — fault isolation is a binary property at a given fault, not a load-dependent crossover.

#### 3.7 Trade-offs

| Microservices advantage (expected) | Cost |
|---|---|
| Separate notification process *should* let ingest + dashboard survive its failure (to be confirmed by the E3 re-run) | 5 containers to monitor and restart; 437 delivery timeouts at 100 users even before fault injection (Comparison 1) |

#### 3.8 Threats to Validity

- The archived 2026-11-26 fault run is invalid (stack unreachable — see 3.4); no current evidence supports H3 either way.
- Monolith fault experiment (`FAULT_NOTIFICATIONS=1` env var) not run yet.
- The fault injected is a container stop, not a partial failure (crash loop, OOM); behaviour may differ.

---

## 6. Architecture Decision Record: Our Recommendation

### ADR-007: Recommended Architecture for PulseFlow

| Field | Content |
|---|---|
| **Title** | Use Event-Driven architecture for PulseFlow at ≤200 concurrent users |
| **Status** | Proposed (pending team sign-off — see Section 10) |
| **Context** | We compared three architectures under equal resource constraints (1.0 CPU total per variant, 512 MB per service / 256 MB gateway, GOAL_CPU_MS=10, 10–200 users, 3 runs, clean re-run 2026-12-05). Event-Driven achieved p95 delivery latency of 66–156 ms across all load steps with zero timeouts. Modular Monolith was nearly tied (63–160 ms, also zero timeouts). Microservices collapsed at 100 users (7,784 ms p95, 65.5% timeouts; 100% timeouts at 200). Source: `benchmark/results/summary.md`. |
| **Decision** | Deploy Event-Driven (`Event_Driven/Event_Backend`) as the production backend for the current load range (≤200 concurrent users). |
| **Alternatives considered** | **Modular Monolith:** simpler to debug (direct call stack), better fault isolation for the notification module than the monolith form of Event-Driven, but synchronous GOAL_CPU_MS blocking causes earlier degradation. Recommended **if** responsiveness target is relaxed to 400 ms and load is ≤100 users. **Microservices:** best fault isolation for individual services, independent deployability, but 3-hop critical path made it unusable at 100+ users on equal resources. Recommended **only if** a scale-out round (E2) shows selective goal-service replication brings p95 degradation back under 20% — that experiment is in progress. |
| **Consequences (trade-offs)** | **Better:** p95 ≤156 ms at 200 users with zero timeouts; lowest degradation (+136% vs Modular +154%). **Worse:** Acknowledged steps before DB write creates a durability window (H4 — not fully tested); cannot scale replicas without adding a message broker; in-process EventBus loses events on crash. |
| **Governance / compliance** | Monitor `delivery_p95_seconds` in Grafana; alert if it exceeds 200 ms. If load exceeds 400 users, run scale-out round 2 and re-evaluate. If durability requirement tightens, switch ingest to synchronous DB write (Modular pattern) or add a message broker. |
| **Related ADRs** | ADR-001 (three styles, one decision), ADR-002 (sync HTTP in Microservices), ADR-003 (Redis Pub/Sub hub), ADR-004 (module boundaries), ADR-005 (database per service), ADR-006 (GOAL_CPU_MS controlled variable) |
| **When to revisit** | If peak concurrent users exceeds 400, or if goal evaluation CPU cost increases beyond 20 ms, or if durability SLA requires zero acknowledged-but-unsaved steps. |

---

## 7. Design Patterns in Our Project

### 7.1 Observer / Publish-Subscribe (Behavioural)

**Problem it solves:** The step ingest handler must trigger goal evaluation and notification delivery without knowing how many consumers exist or waiting for them to finish.

**Where:** `Event_Driven/Event_Backend/src/utils/eventBus.js` (`EventBus.publish`), `src/consumers/goalConsumer.js` (`eventBus.on(EVENTS.STEP_UPDATED, ...)`)

**How it works:**

```js
// eventBus.js — publisher
publish(event, data) {
  if (!process.env.QUIET) console.log(`[EVENT] ${event}:`, JSON.stringify(data));
  this.emit(event, data);   // Node EventEmitter — O(N) listener notify
}

// goalConsumer.js — subscriber
eventBus.on(EVENTS.STEP_UPDATED, async (data) => {
  const fitnessRecord = await FitnessData.findOneAndUpdate(...);
  if (totalSteps >= goal.target) {
    eventBus.publish(EVENTS.GOAL_REACHED, { userId, ... });
  }
});
```

```mermaid
classDiagram
    class EventBus {
        +publish(event, data)
        +on(event, handler)
    }
    class TelemetryRoute {
        +handleStepsPost()
    }
    class GoalConsumer {
        +onStepUpdated(data)
    }
    class NotificationConsumer {
        +onGoalReached(data)
    }
    TelemetryRoute --> EventBus : publish STEP_UPDATED
    EventBus --> GoalConsumer : notify
    GoalConsumer --> EventBus : publish GOAL_REACHED
    EventBus --> NotificationConsumer : notify
```

**Why it fits:** Decouples the HTTP handler from downstream consumers; new consumers can subscribe without changing the ingest code. **Trade-off:** in-process only — a crash between publish and consumer loses the event (documented in H4 and ADR-007).

---

### 7.2 Facade (Structural)

**Problem it solves:** The Modular Monolith must prevent cross-module coupling while still allowing one module to trigger another's behaviour.

**Where:** Each module's `index.js` in `Modular_Monolith/Modular_Backend/src/modules/*/index.js`. For example `src/modules/goals/index.js` exports `evaluate(userId)` as the only public API; internal models and DB calls are hidden.

**How it works:**

```js
// goals/index.js — the facade
const Goal = require('./models');
const { burnCpu } = require('../../utils/cpu');

async function evaluate(userId) {
  burnCpu(parseInt(process.env.GOAL_CPU_MS || '0'));
  const goals = await Goal.find({ userId, achieved: false });
  // ... check and save
  return { reached, goal };
}

module.exports = { evaluate, createGoal, getGoals, getActiveGoals };
// models.js, controller.js — NOT exported
```

```mermaid
classDiagram
    class GoalsFacade {
        +evaluate(userId)
        +createGoal(data)
        +getGoals(userId)
    }
    class GoalModel {
        +find()
        +findById()
        +save()
    }
    class TelemetryModule {
        +ingestSteps()
    }
    TelemetryModule --> GoalsFacade : evaluate(userId)
    GoalsFacade --> GoalModel : internal
```

**Why it fits:** Enforces the module boundary without a process boundary. `scripts/check-modules.js` automatically rejects any import that bypasses the facade — the pattern is enforced, not just convention. **Trade-off:** any change to the internal implementation requires no caller changes, but adding a new public operation requires updating the facade.

---

### 7.3 Adapter (Structural)

**Problem it solves:** SSE connections for real-time notification delivery live inside one process. When the Modular Monolith runs as multiple replicas, an ingest POST on Replica A cannot reach a client's SSE connection on Replica B using an in-process map.

**Where:** `Modular_Monolith/Modular_Backend/src/modules/notifications/NotificationHub.js` and `Microservices/notification-service/src/hub.js`

**How it works:** `NotificationHub` has a common `push(userId, notification)` interface. The `InMemoryAdapter` stores connections in a local `Map`. The `RedisAdapter` publishes to a Redis channel; every replica subscribes and delivers locally.

```js
// NotificationHub.js — Adapter pattern
class NotificationHub {
  constructor(adapter) { this.adapter = adapter; }
  register(userId, res)  { this.adapter.register(userId, res); }
  unregister(userId, res){ this.adapter.unregister(userId, res); }
  push(userId, notification) { this.adapter.push(userId, notification); }
}
// At startup: new NotificationHub(new RedisAdapter(redisClient))
```

```mermaid
classDiagram
    class NotificationHub {
        +register(userId, res)
        +push(userId, notification)
    }
    class InMemoryAdapter {
        +register(userId, res)
        +push(userId, notification)
    }
    class RedisAdapter {
        +register(userId, res)
        +push(userId, notification)
        -publisher
        -subscriber
    }
    NotificationHub --> InMemoryAdapter : uses in tests
    NotificationHub --> RedisAdapter : uses in production
```

**Why it fits:** Swapping the adapter at startup enables horizontal scaling without changing any notification business logic. **Trade-off:** Redis becomes a single point of failure for notification delivery — if `redis-modular` is down, no SSE delivery works across replicas.

---

## 8. How We Used the AI Coding Agent

- **Scaffolding:** The agent (Antigravity) generated the full Modular Monolith module structure, Microservices gateway routing, Docker Compose profiles, and the Prometheus prometheus.yml scrape targets from detailed per-worker briefs specifying file paths, public API signatures, and integration contracts.
- **Instrumentation:** The agent wired `db_operations_total` as a Mongoose plugin (first-require before schema compilation), added `downstream_call_duration_seconds` histograms to inter-service calls, and fixed the `notification_listeners` gauge teardown — all verified live.
- **What the team caught in review:** The agent initially faked delivery latency in the load generator with `Math.random()` and hardcoded 85% empty polls. The team identified this during review (the numbers looked suspiciously round). The agent rewrote `loadgen.js` to open real SSE connections and issue real HTTP poll calls. This is the most important correction — without it, all delivery latency numbers would have been fabricated.
- **Pattern enforcement:** The agent wrote `scripts/check-modules.js` to automatically reject cross-module imports. It is wired into `npm test` (we have not verified it ran before every historical commit — see Section 10).
- **Agent plans and reviews:** Agent instructions and progress notes are in `benchmark/PROGRESS.md`; the pre-registered hypotheses are in `benchmark/docs/HYPOTHESES.md`.

---

## 9. Final Presentation Plan

| # | Segment | Minutes | Content | Presenter | Backup |
|---|---|---|---|---|---|
| 1 | Product and features | 1 min | What PulseFlow does, features done/cut, archetype | **Poorna** | Sourabha |
| 2 | Architecture journey | 2 min | Polling → 3-way; planned vs built diagram; why we changed | **Suhas** | Siddharth |
| 3 | Comparison set-up | 1.5 min | The one decision, held constants, H1 + H2 hypothesis | **Siddharth** | Suhas |
| 4 | Live demo | 2.5 min | compare.html race + Grafana Row 1 | **Sourabha** | Poorna |
| 5 | Results and crossover | 2 min | Delivery table, verdict words, crossover, threats | **Siddharth** | Sourabha |
| 6 | Fault isolation (Comparison 3) | 1.5 min | H3 set-up, result, what it means | **Poorna** | Suhas |
| 7 | Recommendation (ADR) | 1 min | ADR-007 decision, when to revisit | **Suhas** | Poorna |
| 8 | Design patterns | 1.5 min | Observer (Event-Driven), Facade (Modular), Adapter (Hub) | **Sourabha** | Siddharth |
| 9 | AI agent + close | 1 min | Fake loadgen catch, takeaway | **Poorna** | Sourabha |

**Demo commands (PowerShell):**
```powershell
# 1. Start all three variants (event has no compose profile — always started;
#    modular/micro need their profiles activated)
docker compose --profile modular --profile micro up -d

# 2. Open compare page
Start-Process "http://localhost:5001/compare.html"

# 3. Open Grafana
Start-Process "http://localhost:3000"

# 4. Run load generator (Siddharth's machine)
node benchmark/loadgen.js
```
Use a **new userId** every demo: `demo_$(Get-Date -Format "HHmmss")`. Record a backup video of the compare page race before the presentation.

**Questions we expect:**

| Question | Lead | Backed by |
|---|---|---|
| Why did Event-Driven beat Modular at low load? | Sourabha | Section 1.5 — GOAL_CPU_MS blocks event loop in Modular |
| Why did Microservices collapse at 100 users? | Siddharth | Section 2.5 — cascading timeout propagation; goal-service CPU saturated |
| Is the durability risk in Event-Driven real? | Suhas | H4 — acknowledged before DB write; E4 not completed |
| What would it take to scale Microservices fairly? | Poorna | ADR-007 — E2 (scale out goal-service) is the experiment that answers this; run in progress |
| Why didn't you test the monolith fault? | Siddharth | Section 3.8 — time constraint; listed as open item |

---

## 10. Open Items

- [x] **ADR-001** (three styles, one differing decision) written → `docs/adr/ADR-001-three-styles-single-decision.md`.
- [x] **ADR-006** (GOAL_CPU_MS controlled variable) written → `docs/adr/ADR-006-goal-cpu-ms-controlled-variable.md`. The recommendation ADR is renumbered to **ADR-007**.
- [x] **E1 clean re-run** completed (2026-12-05): one variant at a time, 3 runs × 10/50/100/200 users; replaced the contaminated 2026-11-26 CSVs (archived in `benchmark/results/legacy_e1_20261126/`). All numbers in Sections 1, 4, 5 and ADR-007 refreshed from the new `summary.md`.
- [ ] **TODO(team):** E4 Durability experiment (kill-after-200, 20 trials per variant) not completed. H4 is unverified. Scheduled after E1.
- [ ] **TODO(team):** E2 Scale-out (replicate goal-service / Modular app / Event replicas). Scheduled after E1+E4; H2 verdict is **not tested** until it runs.
- [ ] **TODO(team):** E3 monolith fault injection (`FAULT_NOTIFICATIONS=1`) not completed. H3 is only half-tested. Scheduled after E1.
- [ ] **TODO(team):** Add Grafana screenshots to `docs/img/` (Rows 1–3 from E1 run) and link them in Section 5.
- [ ] **TODO(team):** Add Week 5 architecture diagram (original charter diagram) to `docs/img/` with its date, then fill in Section 3.1.
- [ ] **TODO(team):** Confirm team archetype (A/B/C/D) for the title block.

---

## Appendix A — How to Reproduce

```powershell
# Prerequisites: Docker Desktop running, Node.js 18+

# Start ONE variant at a time for benchmarking (event has no profile;
# modular/micro need explicit profiles — see benchmark/scripts/e1_clean_rerun.sh)
docker compose up -d mongo-event redis-event event-app        # Event-Driven on :5001
docker compose --profile modular up -d    # Modular Monolith on :5011
docker compose --profile micro up -d      # Microservices on :5021

# Run load generator (VARIANT selects a single variant)
$env:VARIANT="event"; node benchmark/loadgen.js

# Check results
Get-Content benchmark/results/summary.md

# Regenerate aggregate after adding new CSVs
node benchmark/analysis/aggregate.js

# Check module boundaries (Modular Monolith)
node Modular_Monolith/Modular_Backend/src/scripts/check-modules.js

# Grafana dashboard: http://localhost:3000
# Prometheus: http://localhost:9090
```

---

## Appendix B — Raw Data

| File | Contents |
|---|---|
| `benchmark/results/e1-event_run[1-3]-levels.csv` | E1 Event-Driven, 3 runs, 10/50/100/200 users (clean re-run 2026-12-05) |
| `benchmark/results/e1-modular_run[1-3]-levels.csv` | E1 Modular Monolith, 3 runs |
| `benchmark/results/e1-micro_run[1-3]-levels.csv` | E1 Microservices, 3 runs |
| `benchmark/results/legacy_e1_20261126/` | Archived 2026-11-26 CSVs (contaminated double-batch — not used) |
| `benchmark/results/legacy_polling/` | Old two-way Event-Driven vs Polling results (archived, not used) |
| `benchmark/results/summary.md` | Aggregated medians across E1 runs only (e3/e8 excluded) |
| `benchmark/results/ENVIRONMENT.md` | Machine specs, container limits, load profile |
| `benchmark/results/RUN_LOG.md` | Start/end times for every run |
| `benchmark/results/logs/` | Full loadgen logs + per-variant `docker compose ps` evidence |
