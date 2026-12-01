#!/usr/bin/env bash
# Audit behaviour flow for ONE style.
# Usage: BASE=http://localhost:5001 PREFIX=event ./benchmark/audit/behaviour_flow.sh
set -u
BASE="${BASE:-http://localhost:5001}"
PREFIX="${PREFIX:-event}"
OUT="${OUT_DIR:-benchmark/results/audit}"
mkdir -p "$OUT"
UID1="audit-${PREFIX}-$(date +%s)-$RANDOM"
echo "USER_ID=$UID1"
echo "BASE=$BASE"

step() { echo; echo "########## $* ##########"; }

step "1. dashboard BEFORE"
DASH0=$(curl -s -w "|HTTP:%{http_code}" "$BASE/api/dashboard/$UID1"); echo "$DASH0"

step "2. create DAILY goal (steps 5000)"
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/goals" -H 'Content-Type: application/json' \
  -d "{\"userId\":\"$UID1\",\"type\":\"steps\",\"target\":5000,\"period\":\"daily\"}"

step "3. create WEEKLY goal (steps 20000)"
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/goals" -H 'Content-Type: application/json' \
  -d "{\"userId\":\"$UID1\",\"type\":\"steps\",\"target\":20000,\"period\":\"weekly\"}"

step "4. list goals"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/goals/$UID1"

step "5. open SSE stream in background (10s)"
SSE_FILE="$OUT/${PREFIX}_sse_$UID1.txt"
curl -sN --max-time 10 "$BASE/api/notifications/$UID1/stream" > "$SSE_FILE" 2>&1 &
SSE_PID=$!
sleep 1

step "6. ingest steps until daily goal reached (5000)"
for chunk in 2000 2000 2000; do
  code=$(curl -s -o /tmp/opencode/ingest.json -w "%{http_code}" -X POST "$BASE/api/telemetry/steps" \
    -H 'Content-Type: application/json' -d "{\"userId\":\"$UID1\",\"steps\":$chunk,\"calories\":10,\"distance\":1.5}")
  echo "POST steps=$chunk -> HTTP $code : $(cat /tmp/opencode/ingest.json)"
  sleep 1
done

step "7. wait for SSE (goal 5000 reached at 6000 steps)"
sleep 6
wait $SSE_PID 2>/dev/null
echo "--- SSE stream content ($SSE_FILE) ---"
cat "$SSE_FILE"
echo "--- GOAL_REACHED present? ---"
grep -c "GOAL_REACHED" "$SSE_FILE" || true

step "8. list notifications"
NOTIF=$(curl -s -w "|HTTP:%{http_code}" "$BASE/api/notifications/$UID1"); echo "$NOTIF"
NID=$(printf '%s' "$NOTIF" | python3 -c "
import sys,json,re
raw=sys.stdin.read().split('|HTTP:')[0]
try:
  d=json.loads(raw); print(d['notifications'][0]['_id'] if d.get('notifications') else '')
except Exception as e: print('')
")
echo "FIRST_NOTIF_ID=$NID"

step "9. unread count before"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/notifications/$UID1/unread-count"

step "10. mark one read"
if [ -n "$NID" ]; then
  curl -s -w "\nHTTP:%{http_code}\n" -X PUT "$BASE/api/notifications/$NID/read"
else
  echo "SKIPPED: no notification id"
fi
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/notifications/$UID1/unread-count"

step "11. dashboard AFTER steps (cache key check, read twice)"
DASH1=$(curl -s -w "|HTTP:%{http_code}" "$BASE/api/dashboard/$UID1"); echo "$DASH1"
sleep 2
DASH2=$(curl -s -w "|HTTP:%{http_code}" "$BASE/api/dashboard/$UID1"); echo "$DASH2"
echo "STEP_TOTAL_BEFORE=$DASH0"
echo "STEP_TOTAL_AFTER=$DASH1"
echo "STEP_TOTAL_AFTER2=$DASH2"

step "12. workout start"
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/workout/start" -H 'Content-Type: application/json' \
  -d "{\"userId\":\"$UID1\",\"workoutType\":\"running\"}"

step "13. workout live metrics x2"
for i in 1 2; do
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/workout/live-metrics" -H 'Content-Type: application/json' \
  -d "{\"userId\":\"$UID1\",\"heartRate\":140,\"calories\":20,\"steps\":300,\"distance\":0.3}"
sleep 1
done

step "14. workout active"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/workout/active/$UID1"

step "15. workout stop (must save + recommendations)"
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/workout/stop" -H 'Content-Type: application/json' \
  -d "{\"userId\":\"$UID1\"}"

step "16. workout history (proof the result was stored)"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/workout/history/$UID1?limit=5"

step "17. dashboard after workout (totals changed?)"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/dashboard/$UID1"

step "18. validation: bad body (no userId)"
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/telemetry/steps" -H 'Content-Type: application/json' -d '{"steps":100}'
curl -s -w "\nHTTP:%{http_code}\n" -X POST "$BASE/api/goals" -H 'Content-Type: application/json' -d '{"userId":"x"}'

step "19. unknown route 404"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/does-not-exist"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/nope"

step "20. meta"
curl -s -w "\nHTTP:%{http_code}\n" "$BASE/api/meta"

step "DONE user=$UID1"
echo "$UID1" > "$OUT/${PREFIX}_last_user.txt"
