#!/usr/bin/env bash
# benchmark/scripts/e2_scaleout_clean.sh — E2 Scale-out (one variant at a time)
#
# Per TASK_SPEC: at the first load level where p95 degradation > 20%:
#   Modular  = replicate whole app 2, 3 times behind nginx
#   Micro    = replicate ONLY goal-service
#   Event    = run 2 replicas and count lost notifications (in-process bus)
#
# Uses benchmark/scripts/e2-override.yml to clear container_name/host ports
# so --scale works. One variant at a time.
#
# Usage: bash benchmark/scripts/e2_scaleout_clean.sh
set -euo pipefail

DOCKER="${DOCKER:-/mnt/c/Users/soura/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe}"
command -v "$DOCKER" >/dev/null 2>&1 || DOCKER="docker"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RESULTS_DIR="$ROOT/benchmark/results"
RUN_LOG="$RESULTS_DIR/RUN_LOG.md"
LOG_DIR="$RESULTS_DIR/logs"
OVERRIDE="$ROOT/benchmark/scripts/e2-override.yml"
mkdir -p "$LOG_DIR"

# First level where degradation > 20% (from clean E1 medians; override via env)
# event/modular: 100u; micro: 50u (already >20% at 50u in run1)
LOAD_USERS="${LOAD_USERS:-100}"
HOLD_S="${HOLD_S:-120}"
WARMUP_S="${WARMUP_S:-20}"

compose() {
  "$DOCKER" compose -f "$ROOT/docker-compose.yml" -f "$OVERRIDE" "$@"
}

stop_everything() {
  compose stop event-app event-lb mongo-event redis-event \
    modular-app modular-lb mongo-modular redis-modular \
    gateway telemetry-service goal-service notification-service workout-service \
    mongo-micro redis-micro >/dev/null 2>&1 || true
}

wait_healthy() {
  local port="$1" deadline=$((SECONDS + 45))
  while [ "$SECONDS" -lt "$deadline" ]; do
    curl -sf "http://localhost:$port/health" >/dev/null 2>&1 && return 0
    sleep 2
  done
  echo "ERROR: port $port never healthy" >&2
  exit 1
}

run_loadgen() {
  local variant="$1" label="$2"
  EXP="e2_scale" RUN_LABEL="$label" VARIANT="$variant" \
    STEPS="$LOAD_USERS" HOLD_S="$HOLD_S" WARMUP_S="$WARMUP_S" \
    REPLICAS="${3:-1}" GOAL_CPU_MS=10 \
    node "$ROOT/benchmark/loadgen.js" >"$LOG_DIR/e2_${label}.log" 2>&1 || true
  grep -E "STAGE SUMMARY|delivered=|timeouts=" "$LOG_DIR/e2_${label}.log" | tail -3 || true
}

echo "=========================================================="
echo " E2 Scale-out — load=${LOAD_USERS} hold=${HOLD_S}s"
echo "=========================================================="

stop_everything
START_ISO=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
RUN_LOG_ENTRIES=()

# -------------------- MICRO: scale goal-service only --------------------
echo ""
echo "########## MICRO: baseline 1 replica vs scale goal-service=2 ##########"
compose --profile micro up -d --wait \
  mongo-micro redis-micro telemetry-service goal-service \
  notification-service workout-service gateway >/dev/null
wait_healthy 5021
run_loadgen micro "micro_baseline_rep1" 1

echo "--- Scaling goal-service to 2 replicas ---"
compose --profile micro up -d --scale goal-service=2 goal-service >/dev/null
sleep 5
compose --profile micro ps goal-service || true
run_loadgen micro "micro_goal_rep2" 2

# Count goals hit across replicas (best-effort evidence)
GOAL_HITS=$(compose --profile micro ps goal-service 2>/dev/null | grep -c "goal-service" || echo "?")
RUN_LOG_ENTRIES+=("- **Micro**: baseline rep1 → e2_scale-micro_baseline_rep1-levels.csv; scale goal-service=2 → e2_scale-micro_goal_rep2-levels.csv (containers: $GOAL_HITS)")

compose --profile micro stop gateway telemetry-service goal-service \
  notification-service workout-service mongo-micro redis-micro >/dev/null 2>&1 || true
sleep 3

# -------------------- MODULAR: 1 → 2 → 3 behind nginx --------------------
echo ""
echo "########## MODULAR: baseline vs 2 and 3 replicas behind nginx ##########"
# Baseline without LB: start modular-app alone on 5011 (override clears ports, so re-add via direct run)
# Simpler: use override with LB from the start for scaled runs; baseline uses root compose alone.
"$DOCKER" compose -f "$ROOT/docker-compose.yml" --profile modular up -d --wait \
  mongo-modular redis-modular modular-app >/dev/null
wait_healthy 5011
run_loadgen modular "modular_baseline_rep1" 1
"$DOCKER" compose -f "$ROOT/docker-compose.yml" stop modular-app >/dev/null 2>&1 || true
sleep 2

for n in 2 3; do
  echo "--- Scaling modular-app to $n replicas behind nginx ---"
  compose --profile modular up -d --wait --scale "modular-app=$n" \
    mongo-modular redis-modular modular-app modular-lb >/dev/null
  wait_healthy 5011
  compose --profile modular ps modular-app || true
  run_loadgen modular "modular_rep${n}" "$n"
  compose --profile modular stop modular-lb modular-app >/dev/null 2>&1 || true
  sleep 2
done
RUN_LOG_ENTRIES+=("- **Modular**: baseline → e2_scale-modular_baseline_rep1-levels.csv; rep2 → e2_scale-modular_rep2-levels.csv; rep3 → e2_scale-modular_rep3-levels.csv (nginx LB on :5011)")

# -------------------- EVENT: 2 replicas, count lost notifications --------------------
echo ""
echo "########## EVENT: baseline vs 2 replicas (expect lost notifications) ##########"
"$DOCKER" compose -f "$ROOT/docker-compose.yml" up -d --wait \
  mongo-event redis-event event-app >/dev/null
wait_healthy 5001
run_loadgen event "event_baseline_rep1" 1
"$DOCKER" compose -f "$ROOT/docker-compose.yml" stop event-app >/dev/null 2>&1 || true
sleep 2

echo "--- Scaling event-app to 2 replicas behind nginx ---"
compose --profile event up -d --wait --scale event-app=2 \
  mongo-event redis-event event-app event-lb >/dev/null
wait_healthy 5001
compose --profile event ps event-app || true
run_loadgen event "event_rep2" 2

# Evidence: notifications created vs SSE-delivered is in the loadgen CSV (timeouts)
RUN_LOG_ENTRIES+=("- **Event**: baseline → e2_scale-event_baseline_rep1-levels.csv; rep2 (in-process bus, expect lost notifications) → e2_scale-event_rep2-levels.csv")

stop_everything
END_ISO=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

{
  echo ""
  echo "### E2 Scale-out ($START_ISO to $END_ISO)"
  echo "- Load: $LOAD_USERS users, hold ${HOLD_S}s, warmup ${WARMUP_S}s"
  for line in "${RUN_LOG_ENTRIES[@]}"; do echo "$line"; done
  echo "- Override: benchmark/scripts/e2-override.yml (!reset container_name/ports)"
} >> "$RUN_LOG"

echo ""
echo "E2 complete."
