#!/usr/bin/env bash
# Lesson 2.4, homework 2e: feature folders. src/ root keeps only app.ts, server.ts and config.ts;
# bookings/, services/ and health/ hold their router, service, repository and model files;
# shared/ holds code every feature may use; middleware/ is unchanged.
# Checks: the new files exist and the old ones are gone; each type is declared in its model file
# only; shared/ and the repositories import in one direction only; /health is a router mounted at
# /health; then the same responses as before for /health, /services and /bookings; clean log.
# Starts its own server (port 3985, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-layout.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3985
BASE="http://localhost:$PORT"
TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
LOG="$TMP/server.log"
PASS=0
FAIL=0
PID=""

cleanup() {
  [[ -n "$PID" ]] && kill "$PID" 2>/dev/null && wait "$PID" 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT

if curl -s -o /dev/null "$BASE/health"; then
  echo "Something is already running on port $PORT. Stop it and run again."
  exit 1
fi

pass() { echo "✅ $1"; PASS=$((PASS + 1)); }
fail() { echo "❌ $1"; FAIL=$((FAIL + 1)); }

# check <label> <actual> <expected>
check() {
  if [[ "$2" == "$3" ]]; then
    pass "$1"
  else
    fail "$1: expected $3, got $2"
  fi
}

# request <curl args...>: sets STATUS and BODY.
request() {
  local out
  out=$(curl -s -w $'\n%{http_code}' "$@")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
}

echo "--- Files"

MISSING=""
for f in \
  src/shared/business-rule-error.ts src/shared/guards.ts \
  src/health/health.router.ts \
  src/bookings/bookings.router.ts src/bookings/bookings.service.ts \
  src/bookings/bookings.repository.ts src/bookings/bookings.model.ts \
  src/services/services.router.ts src/services/services.repository.ts \
  src/services/services.model.ts; do
  [[ -e "$f" ]] || MISSING="$MISSING $f"
done
if [[ -z "$MISSING" ]]; then
  pass "#1 the feature and shared files exist"
else
  fail "#1 the feature and shared files exist: missing$MISSING"
fi

LEFT=""
for f in src/routes src/bookings.ts src/booking-storage.ts src/booking-model.ts src/services.ts \
  src/guards.ts src/business-rule-error.ts; do
  [[ -e "$f" ]] && LEFT="$LEFT $f"
done
if [[ -z "$LEFT" ]]; then
  pass "#2 the old files and src/routes/ are gone"
else
  fail "#2 the old files and src/routes/ are gone: still there:$LEFT"
fi

ROOT_FILES=$(find src -maxdepth 1 -type f -name '*.ts' | sort | tr '\n' ' ' | sed 's/ *$//')
check "#3 src/ root has only app.ts, config.ts and server.ts" "$ROOT_FILES" "src/app.ts src/config.ts src/server.ts"

echo
echo "--- Models and import direction"

SERVICE_TYPE=$(grep -rlE 'type Service\s*=' src | tr '\n' ' ' | sed 's/ *$//')
check "#4 the Service type is declared only in src/services/services.model.ts" "$SERVICE_TYPE" "src/services/services.model.ts"

BOOKING_TYPE=$(grep -rlE 'type Booking\s*=' src | tr '\n' ' ' | sed 's/ *$//')
check "#5 the Booking type is declared only in src/bookings/bookings.model.ts" "$BOOKING_TYPE" "src/bookings/bookings.model.ts"

if grep -rqE 'from "\.\./(bookings|services|health|middleware|app|server|config)' src/shared 2>/dev/null; then
  fail "#6 shared/ imports nothing from the features, middleware or the app: found $(grep -rnE 'from "\.\./(bookings|services|health|middleware|app|server|config)' src/shared | tr '\n' ' ')"
else
  pass "#6 shared/ imports nothing from the features, middleware or the app"
fi

if grep -sqE '\.(router|service)\.js"' src/bookings/bookings.repository.ts src/services/services.repository.ts; then
  fail "#7 repositories import no routers or services: found $(grep -nE '\.(router|service)\.js"' src/bookings/bookings.repository.ts src/services/services.repository.ts | tr '\n' ' ')"
else
  pass "#7 repositories import no routers or services"
fi

if grep -sqE 'Router\(' src/health/health.router.ts && grep -sqE 'app\.use\(\s*"/health"\s*,' src/app.ts; then
  pass "#8 /health is a router mounted with app.use(\"/health\", ...)"
else
  fail "#8 /health is a router mounted with app.use(\"/health\", ...): not found"
fi

echo
echo "--- Server"

BOOKINGS_FILE="$TMP/data/bookings.json" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
PID=$!
STARTED=no
for _ in $(seq 1 100); do
  if curl -s -o /dev/null "$BASE/health"; then
    STARTED=yes
    break
  fi
  kill -0 "$PID" 2>/dev/null || break
  sleep 0.1
done

if [[ "$STARTED" != yes ]]; then
  fail "#9 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#9 server starts"

echo
echo "--- Same responses as before"

NOT_FOUND='{"error":"Not found"}'

request "$BASE/health"
if [[ "$STATUS" == 200 && "$BODY" == '{"status":"ok","uptime":'* ]]; then
  pass "#10 GET /health → 200 {status: ok, uptime}"
else
  fail "#10 GET /health → 200 {status: ok, uptime}: got $STATUS $BODY"
fi

request "$BASE/health/"
check "#11 GET /health/ → JSON 404" "$STATUS $BODY" "404 $NOT_FOUND"

request -X POST "$BASE/health"
check "#12 POST /health → JSON 404" "$STATUS $BODY" "404 $NOT_FOUND"

request "$BASE/services"
SERVICE_IDS=$(printf '%s' "$BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{process.stdout.write(JSON.parse(s).map(x=>x.id).join(","))}catch{}})')
check "#13 GET /services → 200 with the active services" "$STATUS $SERVICE_IDS" "200 s1,s2,s3"

request "$BASE/services/s4"
check "#14 GET /services/s4 (inactive) → 404" "$STATUS $BODY" '404 {"error":"Service not found"}'

request -X POST "$BASE/bookings" -H "Content-Type: application/json" \
  -d '{"serviceId":"s2","clientName":"Layout Test","startTime":"2099-11-01T10:00:00Z"}'
check "#15 POST /bookings → 201" "$STATUS" "201"

ID=$(printf '%s' "$BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{process.stdout.write(JSON.parse(s).id??"")}catch{}})')
request "$BASE/bookings/$ID"
check "#16 GET /bookings/<new id> → 200" "$STATUS" "200"

sleep 0.2
if grep -qiE "error|failed" "$LOG"; then
  fail "#17 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#17 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
