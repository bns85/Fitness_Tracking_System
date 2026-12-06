# ADR-006: GOAL_CPU_MS as a Controlled Variable

## Status
Accepted

## Context

Goal evaluation is the CPU-hot path in all three variants (step ingest → goal check → notification). Without controlled CPU work, goal evaluation would be a few MongoDB queries — too cheap to expose the architectural difference in how each style absorbs CPU pressure on the ingest path.

Real workloads vary in goal complexity, so we needed a single, honest, identical knob rather than different business logic per variant.

## Decision

Introduce `GOAL_CPU_MS` (default **10 ms**): one `burnCpu(ms)` busy loop (using `process.hrtime.bigint()`) called **exactly once per goal evaluation, inside the goal logic only**, in every variant.

- Same helper implementation in all three variants.
- The value is set to `10` for every benchmark run (compose env + loadgen env agree; verified in-container during the 2026-12-05 clean re-run).
- `GOAL_CPU_MS=0` is allowed for ablation runs but was not used for reported results.

## Consequences

- Differences in latency and degradation are attributable to where the CPU work sits relative to the request: Event-Driven burns CPU after the 200 (async consumer), Modular burns it inside the request before the 200, Microservices burns it in a separate process reached over HTTP.
- The busy loop is simulated work, not real computation (database-heavy goals might behave differently) — recorded as a threat to validity.
- If a variant called `burnCpu` more than once per evaluation, the comparison would be invalid; the shared helper and code review keep this honest.

## Governance

Changing `GOAL_CPU_MS` for reported runs invalidates comparison with previous trials — all affected runs must be repeated. Any new experiment must record the value it used (the loadgen writes it into each CSV row's environment).
