#!/usr/bin/env bash
# benchmark/scripts/e4_durability.sh — E4 Durability & Crash Recovery (20 trials/variant)
#
# Per TASK_SPEC: send steps → kill the app container right after HTTP 200 →
# restart → compare steps saved in DB vs steps acknowledged over HTTP.
#
# One variant at a time: starts only that variant's stack, runs 20 trials,
# writes e4_durability-<variant>.csv + RUN_LOG entry, then stops the stack.
#
# Usage: bash benchmark/scripts/e4_durability.sh [variant ...]   # default: event modular micro
set -euo pipefail

DOCKER="${DOCKER:-/mnt/c/Users/soura/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe}"
command -v "$DOCKER" >/dev/null 2>&1 || DOCKER="docker"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RESULTS_DIR="$ROOT/benchmark/results"
RUN_LOG="$RESULTS_DIR/RUN_LOG.md"
LOG_DIR="$RESULTS_DIR/logs"
mkdir -p "$LOG_DIR"

TRIALS="${TRIALS:-20}"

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

# App container to kill + DB coordinates for the steps collection
spec_of() {
  case "$1" in
    event)     echo "event-app|mongo-event|fitness_event|fitnessdatas" ;;
    modular)   echo "modular-app|mongo-modular|fitness_modular|telemetry_fitness_data" ;;
    micro)     echo "telemetry-service|mongo-micro|fitness_telemetry|fitnessdatas" ;;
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
  local port="$1"
  for _ in $(seq 1 40); do
    curl -m 2 -sf "http://localhost:$port/health" >/dev/null 2>&1 && return 0
    sleep 2
  done
  echo "ERROR: port $port never became healthy" >&2
  exit 1
}

echo "=========================================================="
echo " E4 Durability — $TRIALS kill-after-200 trials per variant"
echo " Variants: ${VARIANTS[*]}"
echo "=========================================================="

stop_all_variants

for variant in "${VARIANTS[@]}"; do
  IFS='|' read -r APP_C MONGO_C DB COLL <<< "$(spec_of "$variant")"
  port=$(port_of "$variant")

  echo "--- Starting ONLY variant: $variant ---"
  # shellcheck disable=SC2046
  "$DOCKER" compose up -d --wait $(services_of "$variant") >/dev/null
  wait_healthy "$port"

  # Fresh DB so countDocuments({userId}) is unambiguous
  if [ "$variant" = "micro" ]; then
    for db in fitness_telemetry fitness_goals fitness_notifications fitness_workouts; do
      "$DOCKER" exec mongo-micro mongosh "$db" --quiet --eval "db.dropDatabase()" >/dev/null 2>&1 || true
    done
  else
    "$DOCKER" exec "$MONGO_C" mongosh "$DB" --quiet --eval "db.dropDatabase()" >/dev/null 2>&1 || true
  fi
  wait_healthy "$port"

  CSV="$RESULTS_DIR/e4_durability-${variant}.csv"
  echo "variant,trial,http_status,acked,saved,recovered_s" > "$CSV"

  acked=0
  saved=0
  START_ISO=$(date -u +"%Y-%m-%dT%H:%M:%S.%3NZ")

  for t in $(seq 1 "$TRIALS"); do
    user="dura_${variant}_t${t}_$(date +%s%N | cut -c1-16)"
    status=$(curl -m 5 -s -o /dev/null -w "%{http_code}" -X POST "http://localhost:$port/api/telemetry/steps" \
      -H "Content-Type: application/json" \
      -d "{\"userId\":\"$user\",\"steps\":500,\"calories\":15,\"distance\":0.2}" || true)
    status="${status:-000}"
    a=0; s=0
    if [ "$status" = "200" ]; then a=1; acked=$((acked + 1)); fi

    # Crash the app right after the HTTP response.
    # NOTE: docker kill does NOT honor restart:unless-stopped on Docker Desktop
    # (treated as a manual stop) — must explicitly docker start afterward.
    "$DOCKER" kill "$APP_C" >/dev/null 2>&1 || true
    t_kill=$(date +%s%N)
    "$DOCKER" start "$APP_C" >/dev/null 2>&1 || true

    # Wait for the killed app to come back.
    # Require Docker health=healthy (when a healthcheck exists) — container
    # status "running" is not enough: Node may not be listening yet, which
    # made the gateway return 502 on subsequent micro trials.
    # For micro the public port is the gateway (stays up), so also require
    # the killed telemetry-service container to be healthy.
    rec=""
    for _ in $(seq 1 60); do
      port_ok=0
      if curl -m 2 -sf "http://localhost:$port/health" >/dev/null 2>&1; then port_ok=1; fi
      app_ok=1
      st=$("$DOCKER" inspect -f '{{.State.Status}}' "$APP_C" 2>/dev/null || echo missing)
      hlth=$("$DOCKER" inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$APP_C" 2>/dev/null || echo missing)
      [ "$st" = "running" ] || app_ok=0
      # none = no healthcheck defined; healthy = passing
      if [ "$hlth" != "none" ] && [ "$hlth" != "healthy" ]; then app_ok=0; fi
      if [ "$port_ok" = 1 ] && [ "$app_ok" = 1 ]; then
        t_ok=$(date +%s%N)
        rec=$(awk "BEGIN{printf \"%.1f\", ($t_ok - $t_kill) / 1000000000}")
        break
      fi
      sleep 1
    done
    if [ -z "$rec" ]; then
      echo "ERROR: $APP_C did not recover within 60s (trial $t)" >&2
      exit 1
    fi

    # Micro: gateway /health only proves the gateway is up — also require a
    # real proxied ingest to succeed before counting the trial as recovered.
    if [ "$variant" = "micro" ]; then
      proxied=""
      for _ in $(seq 1 30); do
        pcode=$(curl -m 3 -s -o /dev/null -w "%{http_code}" -X POST "http://localhost:$port/api/telemetry/steps" \
          -H "Content-Type: application/json" \
          -d "{\"userId\":\"recov_${t}_$(date +%s%N | cut -c1-10)\",\"steps\":1,\"calories\":0,\"distance\":0}" || true)
        if [ "${pcode:-000}" = "200" ]; then
          t_ok=$(date +%s%N)
          proxied=$(awk "BEGIN{printf \"%.1f\", ($t_ok - $t_kill) / 1000000000}")
          break
        fi
        sleep 1
      done
      if [ -n "$proxied" ]; then rec="$proxied"; fi
    fi

    # Did the acknowledged step survive?
    count=$("$DOCKER" exec "$MONGO_C" mongosh "$DB" --quiet \
      --eval "db['$COLL'].countDocuments({userId:'$user'})" 2>/dev/null | tr -d '[:space:]' || echo 0)
    if [ "${count:-0}" -ge 1 ] 2>/dev/null; then s=1; saved=$((saved + 1)); fi

    echo "$variant,$t,$status,$a,$s,$rec" >> "$CSV"
    printf "  trial %02d/%d  http=%s acked=%s saved=%s recover=%ss\n" \
      "$t" "$TRIALS" "$status" "$a" "$s" "$rec"
    sleep 1
  done

  END_ISO=$(date -u +"%Y-%m-%dT%H:%M:%S.%3NZ")
  lost=$((acked - saved))

  cat <<EOF >> "$RUN_LOG"

### E4 Durability — $variant ($START_ISO to $END_ISO)
- Trials: $TRIALS kill-after-200 | Acknowledged (HTTP 200): $acked | Persisted in DB: $saved | **Lost: $lost**
- Killed container: $APP_C | Checked: $MONGO_C/$DB/$COLL
- CSV: benchmark/results/e4_durability-${variant}.csv
EOF

  echo ">>> E4 $variant: acked=$acked saved=$saved lost=$lost <<<"

  # shellcheck disable=SC2046
  "$DOCKER" compose stop $(services_of "$variant") >/dev/null 2>&1 || true
  sleep 3
done

echo "E4 complete."
