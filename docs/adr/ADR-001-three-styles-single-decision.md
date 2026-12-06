# ADR-001: Compare Three Architectures by Varying Only Component Communication

## Status
Accepted

## Context

The course requires comparing architecture styles on one feature, with a single differing decision and everything else held constant. The original plan compared Event-Driven push against Polling pull, but the professor's review noted that Polling's fixed 5-second interval made it "comparing an ant and a lion" — Polling was structurally disadvantaged and the comparison proved little.

We needed three styles that are all plausible for a fitness backend, so that a difference in results can be attributed to the architectural decision rather than to an obviously weaker competitor.

## Decision

Build the same feature — step ingest, goal evaluation, real-time goal-reached notification — three ways:

1. **Event-Driven** (port 5001): in-process EventEmitter bus; ingest returns 200 before the DB write.
2. **Modular Monolith** (port 5011): direct synchronous module calls behind facades; single process; notification delivered within the request.
3. **Microservices** (port 5021): four domain services over HTTP behind a gateway; database per service.

The single differing decision: **how components notify each other** (in-process event / direct call / HTTP hop).

Held constant across variants: business logic and goal evaluation (`GOAL_CPU_MS=10` simulated work), MongoDB document schemas, load profile (10–200 clients, 120 s hold, 3 runs), total CPU budget (1.0 CPU per variant in round 1), and the shared frontend.

Polling was retired from the benchmark and preserved under `benchmark/results/legacy_polling/` — not deleted.

## Consequences

- Results attribute latency and degradation differences to the communication decision.
- Each variant must expose the same HTTP contract (`benchmark/contract/`), so any one can serve the shared frontend.
- Round 1 gives every variant the same total CPU; selective scale-out (round 2 / E2) is a separate experiment, so Microservices is at a structural disadvantage on CPU split at high load — reported as a threat, not hidden.
- We test one feature only; conclusions do not generalise to other workloads.

## Governance

Revisit this ADR if a fourth style is added, if the held constants change, or if a variant must be dropped for failing the contract tests. Any change to the single differing decision requires re-running all baseline trials.
