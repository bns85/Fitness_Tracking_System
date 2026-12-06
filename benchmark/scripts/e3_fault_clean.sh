#!/usr/bin/env bash
# benchmark/scripts/e3_fault_clean.sh — E3 Fault Isolation (one variant at a time)
#
# Per TASK_SPEC: steady 100 clients.
#   Fault A: notification path fails
#     - micro: stop notification-service container
#     - monoliths (event/modular): FAULT_NOTIFICATIONS=1 (module/consumer throws)
#   Fault B: kill the app container (monoliths: whole app; micro: goal-service —
#     matches prior e3_fault.sh / report language "goal-service vs whole monolith app")
# For each fault: error rate (loadgen), which journeys still work, time to recover.
# Fault start/end are marked with Grafana annotations.
#
# Usage: bash benchmark/scripts/e3_fault_clean.sh [variant ...]
set -euo pipefail

DOCKER="${DOCKER:-/mnt/c/Users/soura/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe}"
command -v "$DOCKER" >/dev/null 2>&1 || DOCKER="docker"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RESULTS_DIR="$ROOT/benchmark/results"
RUN_LOG="$RESULTS_DIR/RUN_LOG.md"
LOG_DIR="$RESULTS_DIR/logs"
GRAFANA="${GRAFANA:-http://localhost:3000}"
mkdir -p "$LOG_DIR"

VARIANTS=("$@")
if [ ${#VARIANTS[@]} -eq 0 ]; then
  VARIANTS=(event modular micro)
fi

port_of() {
  case "$1" in
    event) echo 5001 ;;
    modular) echo 5011 ;;
    micro) echo 5021 ;;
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
  "$DOCKER" compose stop event-app mongo-event redis-event \
    modular-app mongo-modular redis-modular \
    gateway telemetry-service goal-service notification-service workout-service \
    mongo-micro redis-micro >/dev/null 2>&1 || true
}

wait_healthy() {
  local port="$1" deadline=$((SECONDS + 40))
  while [ "$SECONDS" -lt "$deadline" ]; do
    curl -sf "http://localhost:$port/health" >/dev/null 2>&1 && return 0
    sleep 2
  done
  echo "ERROR: port $port never healthy" >&2
  exit 1
}

grafana_annotation() {
  local text="$1"
  local now_ms
  now_ms=$(($(date +%s) * 1000))
  curl -s -X POST "$GRAFANA/api/annotations" \
    -H "Content-Type: application/json" \
    -d "{\"text\":\"$(echo "$text" | sed 's/"/\\\\"/g')\",\"time\":$now_ms,\"tags\":[\"e3-fault\"]}" \
    >/dev/null 2>&1 || true
}

# Journey probes: ingest | dashboard | goal_save | notification_write
# Prints: ingest=OK dashboard=OK goal_save=FAIL notification_write=OK
probe_journeys() {
  local port="$1"
  local uid="e3probe_$(date +%s%N | cut -c1-16)"
  local ing dash goal notif

  ing=$(curl -s -o /dev/null -w "%{http_code}" -m 5 -X POST "http://localhost:$port/api/telemetry/steps" \
    -H "Content-Type: application/json" \
    -d "{\"userId\":\"$uid\",\"steps\":10,\"calories\":1,\"distance\":0.01}" || echo 000)
  dash=$(curl -s -o /dev/null -w "%{http_code}" -m 5 "http://localhost:$port/api/dashboard/$uid" || echo 000)
  goal=$(curl -s -o /dev/null -w "%{http_code}" -m 5 -X POST "http://localhost:$port/api/goals" \
    -H "Content-Type: application/json" \
    -d "{\"userId\":\"$uid\",\"type\":\"steps\",\"target\":10000,\"period\":\"daily\"}" || echo 000)
  # type must be one of the Notification enum values (GOAL_REACHED | WORKOUT_COMPLETED | INACTIVITY)
  notif=$(curl -s -o /dev/null -w "%{http_code}" -m 5 -X POST "http://localhost:$port/api/notifications" \
    -H "Content-Type: application/json" \
    -d "{\"userId\":\"$uid\",\"type\":\"GOAL_REACHED\",\"title\":\"t\",\"message\":\"m\"}" || echo 000)

  fmt() { if [ "$1" = "200" ] || [ "$1" = "201" ]; then echo "OK($1)"; else echo "FAIL($1)"; fi; }
  echo "ingest=$(fmt "$ing") dashboard=$(fmt "$dash") goal_save=$(fmt "$goal") notification_write=$(fmt "$notif")"
}

# Poll until all four journeys return 2xx → prints recovery seconds (or TIMEOUT)
measure_recovery() {
  local port="$1" start now
  start=$(date +%s)
  while true; do
    local res
    res=$(probe_journeys "$port")
    if echo "$res" | grep -q "ingest=OK" && echo "$res" | grep -q "dashboard=OK" \
      && echo "$res" | grep -q "goal_save=OK" && echo "$res" | grep -q "notification_write=OK"; then
      now=$(date +%s)
      echo $((now - start))
      return 0
    fi
    now=$(date +%s)
    if [ $((now - start)) -ge 90 ]; then
      echo "TIMEOUT"
      return 0
    fi
    sleep 2
  done
}

run_loadgen() {
  local variant="$1" label="$2"
  EXP="e3_fault" RUN_LABEL="$label" VARIANT="$variant" \
    STEPS="100" HOLD_S="60" WARMUP_S="10" GOAL_CPU_MS=10 \
    node "$ROOT/benchmark/loadgen.js" >"$LOG_DIR/e3_${label}.log" 2>&1 || true
  # Extract one summary line if present
  grep -E "SUMMARY|delivered|timeouts|p95" "$LOG_DIR/e3_${label}.log" | tail -5 || true
}

echo "=========================================================="
echo " E3 Fault Isolation — variants: ${VARIANTS[*]}"
echo "=========================================================="

stop_all_variants

for variant in "${VARIANTS[@]}"; do
  port=$(port_of "$variant")
  echo ""
  echo "########## VARIANT: $variant (:$port) ##########"

  # Event app has new FAULT_NOTIFICATIONS code — rebuild once
  if [ "$variant" = "event" ]; then
    echo "--- Rebuilding event-app (fault-injection support) ---"
    "$DOCKER" compose build event-app >/dev/null
  fi

  # Start ONLY this variant (default FAULT_NOTIFICATIONS=0)
  # shellcheck disable=SC2046
  FAULT_NOTIFICATIONS=0 "$DOCKER" compose up -d --wait $(services_of "$variant") >/dev/null
  wait_healthy "$port"

  # Fresh-ish DB for probe users (keep it simple: no drop — probes use unique ids)

  echo "--- Baseline journeys ---"
  BASE_PROBE=$(probe_journeys "$port")
  echo "  $BASE_PROBE"
  BASELINE_P95=$(run_loadgen "$variant" "${variant}_baseline" | grep -oE "p95=[0-9.]+s?" | tail -1 || echo "p95=NA")

  # ===================== FAULT A =====================
  echo "--- Fault A: notification path fails ---"
  grafana_annotation "E3 FaultA start ${variant}"
  FA_A_START=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

  case "$variant" in
    micro)
      echo "  stop notification-service"
      "$DOCKER" stop notification-service >/dev/null
      ;;
    modular)
      echo "  recreate modular-app with FAULT_NOTIFICATIONS=1"
      FAULT_NOTIFICATIONS=1 "$DOCKER" compose --profile modular up -d --force-recreate modular-app >/dev/null
      wait_healthy "$port"
      ;;
    event)
      echo "  recreate event-app with FAULT_NOTIFICATIONS=1"
      FAULT_NOTIFICATIONS=1 "$DOCKER" compose up -d --force-recreate event-app >/dev/null
      wait_healthy "$port"
      ;;
  esac
  sleep 3

  FA_A_PROBE=$(probe_journeys "$port")
  echo "  during fault: $FA_A_PROBE"
  echo "--- Fault A loadgen (100 users, 60s hold) ---"
  run_loadgen "$variant" "${variant}_faultA"

  # Clear Fault A
  grafana_annotation "E3 FaultA end ${variant}"
  case "$variant" in
    micro) "$DOCKER" start notification-service >/dev/null 2>&1 || true ;;
    modular) FAULT_NOTIFICATIONS=0 "$DOCKER" compose --profile modular up -d --force-recreate modular-app >/dev/null ;;
    event) FAULT_NOTIFICATIONS=0 "$DOCKER" compose up -d --force-recreate event-app >/dev/null ;;
  esac
  wait_healthy "$port"
  FA_A_REC=$(measure_recovery "$port")
  echo "  recovery after Fault A: ${FA_A_REC}s"

  # ===================== FAULT B =====================
  echo "--- Fault B: kill app container ---"
  grafana_annotation "E3 FaultB start ${variant}"
  FA_B_START=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

  case "$variant" in
    event) "$DOCKER" kill event-app >/dev/null ;;
    modular) "$DOCKER" kill modular-app >/dev/null ;;
    micro) "$DOCKER" kill goal-service >/dev/null ;;
  esac
  sleep 2

  FA_B_PROBE=$(probe_journeys "$port")
  echo "  during fault: $FA_B_PROBE"
  echo "--- Fault B loadgen (100 users, 60s hold) ---"
  run_loadgen "$variant" "${variant}_faultB"

  # Clear Fault B (restart policy unless-stopped usually auto-restarts; ensure started)
  grafana_annotation "E3 FaultB end ${variant}"
  case "$variant" in
    event) "$DOCKER" start event-app >/dev/null 2>&1 || true ;;
    modular) "$DOCKER" start modular-app >/dev/null 2>&1 || true ;;
    micro) "$DOCKER" start goal-service >/dev/null 2>&1 || true ;;
  esac
  wait_healthy "$port"
  FA_B_REC=$(measure_recovery "$port")
  echo "  recovery after Fault B: ${FA_B_REC}s"

  END_ISO=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
  cat <<EOF >> "$RUN_LOG"

### E3 Fault Isolation — $variant ($FA_A_START → $END_ISO)
- Baseline journeys: $BASE_PROBE | $BASELINE_P95
- **Fault A** (notification path): during → $FA_A_PROBE | loadgen: logs/e3_${variant}_faultA.log | recovery: ${FA_A_REC}s
- **Fault B** (kill $([ "$variant" = "micro" ] && echo "goal-service" || echo "${variant}-app")): during → $FA_B_PROBE | loadgen: logs/e3_${variant}_faultB.log | recovery: ${FA_B_REC}s
- Grafana annotations tagged \`e3-fault\` mark fault start/end.
EOF

  # Stop this variant before next
  # shellcheck disable=SC2046
  "$DOCKER" compose stop $(services_of "$variant") >/dev/null 2>&1 || true
  sleep 3
done

echo ""
echo "E3 complete. CSVs: benchmark/results/e3_fault-*.csv (if loadgen wrote them)"
