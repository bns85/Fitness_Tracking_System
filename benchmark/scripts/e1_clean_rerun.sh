#!/usr/bin/env bash
# benchmark/scripts/e1_clean_rerun.sh — Clean E1 re-run, ONE variant at a time.
#
# Why this exists (audit findings 4.1/4.2 + professor review):
#   * The 2026-11-26 E1 CSVs contain a fully-failed first batch (stack down)
#     mixed with a good second batch → timeouts/run-count medians were wrong.
#   * All stacks were up at once → CPU contention threat.
#
# This script:
#   1. Stops polling + every variant stack.
#   2. For each variant: starts ONLY that variant (+ Prometheus/Grafana),
#      resets DBs, health-gates, runs 3 trials × (10,50,100,200) × 120 s hold.
#   3. Stops the variant before starting the next one.
#   4. Writes start/end times + `docker compose ps` evidence to RUN_LOG.md.
#
# Usage:  bash benchmark/scripts/e1_clean_rerun.sh [variant ...]
#         default: event modular micro
set -euo pipefail

DOCKER="${DOCKER:-/mnt/c/Users/soura/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RESULTS_DIR="$ROOT/benchmark/results"
RUN_LOG="$RESULTS_DIR/RUN_LOG.md"
LOG_DIR="$RESULTS_DIR/logs"
mkdir -p "$LOG_DIR"

STEPS="${STEPS:-10,50,100,200}"
HOLD_S="${HOLD_S:-120}"
WARMUP_S="${WARMUP_S:-20}"
RUNS="${RUNS:-run1 run2 run3}"

VARIANTS=("$@")
if [ ${#VARIANTS[@]} -eq 0 ]; then
  VARIANTS=(event modular micro)
fi

port_of() {
  case "$1" in
    event) echo 5001 ;;
    modular) echo 5011 ;;
    micro) echo 5021 ;;
    *) echo "unknown variant $1" >&2; exit 1 ;;
  esac
}

services_of() {
  case "$1" in
    event) echo "mongo-event redis-event event-app" ;;
    modular) echo "mongo-modular redis-modular modular-app" ;;
    micro) echo "mongo-micro redis-micro telemetry-service goal-service notification-service workout-service gateway" ;;
  esac
}

stop_all_variants() {
  echo "--- Stopping all variant stacks + legacy polling ---"
  "$DOCKER" compose stop event-app mongo-event redis-event \
    modular-app mongo-modular redis-modular \
    gateway telemetry-service goal-service notification-service workout-service \
    mongo-micro redis-micro >/dev/null 2>&1 || true
  "$DOCKER" stop polling-app mongo-polling redis-polling >/dev/null 2>&1 || true
}

start_variant() {
  local v="$1"
  echo "--- Starting ONLY variant: $v (+ monitoring) ---"
  # shellcheck disable=SC2046
  "$DOCKER" compose up -d --wait $(services_of "$v") prometheus grafana
}

wait_healthy() {
  local port="$1"
  for _ in $(seq 1 40); do
    if curl -sf "http://localhost:$port/health" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  echo "ERROR: port $port never became healthy" >&2
  exit 1
}

# Prove the API actually works before burning a 10-minute trial on a dead stack
# (this is what the failed 2026-11-26 first batch lacked).
probe_api() {
  local v="$1" port="$2"
  local code
  code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "http://localhost:$port/api/goals" \
    -H "Content-Type: application/json" \
    -d "{\"userId\":\"probe_${v}_$(date +%s)\",\"type\":\"steps\",\"target\":500,\"period\":\"daily\"}" || true)
  if [ "$code" != "200" ] && [ "$code" != "201" ]; then
    echo "ERROR: $v API probe failed (HTTP $code) — refusing to run" >&2
    exit 1
  fi
  echo "API probe OK for $v (HTTP $code)"
}

reset_db() {
  local v="$1"
  if [ "$v" = "micro" ]; then
    for db in fitness_telemetry fitness_goals fitness_notifications fitness_workouts; do
      "$DOCKER" exec mongo-micro mongosh "$db" --quiet --eval "db.dropDatabase()" >/dev/null 2>&1 || true
    done
    "$DOCKER" exec redis-micro redis-cli FLUSHALL >/dev/null 2>&1 || true
  else
    "$DOCKER" exec "mongo-$v" mongosh "fitness_$v" --quiet --eval "db.dropDatabase()" >/dev/null 2>&1 || true
    "$DOCKER" exec "redis-$v" redis-cli FLUSHALL >/dev/null 2>&1 || true
  fi
}

echo "=========================================================="
echo " Clean E1 re-run — one variant at a time"
echo " Variants: ${VARIANTS[*]} | Steps: $STEPS | Hold: ${HOLD_S}s"
echo "=========================================================="

stop_all_variants

for variant in "${VARIANTS[@]}"; do
  port=$(port_of "$variant")
  start_variant "$variant"
  wait_healthy "$port"
  probe_api "$variant" "$port"

  PS_EVIDENCE="$LOG_DIR/e1_${variant}_compose_ps.txt"
  "$DOCKER" compose ps > "$PS_EVIDENCE" 2>&1 || true
  echo "Saved stack evidence → $PS_EVIDENCE"

  for run in $RUNS; do
    START_ISO=$(date -u +"%Y-%m-%dT%H:%M:%S.%3NZ")
    echo ">>> E1 $variant / $run — start $START_ISO <<<"
    reset_db "$variant"
    wait_healthy "$port"

    LOG_FILE="$LOG_DIR/e1_${variant}_${run}.log"
    EXP="e1" RUN_LABEL="${variant}_${run}" VARIANT="$variant" STEPS="$STEPS" \
    HOLD_S="$HOLD_S" WARMUP_S="$WARMUP_S" GOAL_CPU_MS="10" \
    node "$ROOT/benchmark/loadgen.js" 2>&1 | tee "$LOG_FILE"

    END_ISO=$(date -u +"%Y-%m-%dT%H:%M:%S.%3NZ")

    # Fail fast: a run where every ingest errored must not be silently kept.
    BAD=$(awk -F, 'NR>1 && $18==0 && $19>0 {c++} END{print c+0}' "$RESULTS_DIR/e1-${variant}_${run}-levels.csv" 2>/dev/null || echo 0)
    if [ "$BAD" -gt 0 ]; then
      echo "ERROR: $BAD failed stage row(s) in e1-${variant}_${run}-levels.csv" >&2
      exit 1
    fi

    cat <<EOF >> "$RUN_LOG"

### E1 clean re-run — $variant / $run ($START_ISO to $END_ISO)
- Variant: $variant (ONLY stack up; others stopped — see logs/e1_${variant}_compose_ps.txt)
- Port: $port | Stages: $STEPS | Hold: ${HOLD_S}s | Warmup: ${WARMUP_S}s | GOAL_CPU_MS=10
- API probe passed before run; 0 failed stage rows after run
- Log: benchmark/results/logs/e1_${variant}_${run}.log
- CSV: benchmark/results/e1-${variant}_${run}-levels.csv
EOF
    echo "<<< E1 $variant / $run — end $END_ISO >>>"
    sleep 5
  done

  echo "--- Stopping $variant before next variant ---"
  # shellcheck disable=SC2046
  "$DOCKER" compose stop $(services_of "$variant") >/dev/null 2>&1 || true
  sleep 5
done

echo "Running aggregate..."
node "$ROOT/benchmark/analysis/aggregate.js" "$RESULTS_DIR"
echo "E1 clean re-run COMPLETE."
