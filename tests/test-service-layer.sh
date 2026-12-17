#!/usr/bin/env bash
# Lesson 2.4, homework 2f: controllers talk only to their service; business rules live in services;
# repositories only store and find data.
# Checks: no router imports a repository; each router imports its own service; services.service.ts
# holds the "inactive = doesn't exist" rule and services.repository.ts has no rule and doesn't export
# the raw list; the bookings service gets services through the services service; then the same
# responses as before for every /services and /bookings read and the inactive-service rule; clean log.
# Starts its own server (port 3984, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-service-layer.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3984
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

# json <expression>: evaluates a JS expression on the parsed BODY (as `b`), prints the result.
json() {
  printf '%s' "$BODY" | node -e '
    let s = "";
    process.stdin.on("data", (c) => (s += c)).on("end", () => {
      try {
        const b = JSON.parse(s);
        process.stdout.write(String(eval(process.argv[1])));
      } catch {
        process.stdout.write("<not JSON>");
      }
    });' "$1"
}

SERVICES_SERVICE="src/services/services.service.ts"
SERVICES_REPO="src/services/services.repository.ts"

echo "--- Source"

if grep -sqE '\.repository\.js"' src/*/*.router.ts; then
  fail "#1 no router imports a repository: found $(grep -nE '\.repository\.js"' src/*/*.router.ts | tr '\n' ' ')"
else
  pass "#1 no router imports a repository"
fi

if grep -sqE 'from "\./bookings\.service\.js"' src/bookings/bookings.router.ts &&
  grep -sqE 'from "\./services\.service\.js"' src/services/services.router.ts; then
  pass "#2 each router imports its own service"
else
  fail "#2 each router imports its own service: an import of ./bookings.service.js or ./services.service.js is missing"
fi

if grep -sqE '\.active\b' "$SERVICES_SERVICE"; then
  pass "#3 $SERVICES_SERVICE holds the active rule"
else
  fail "#3 $SERVICES_SERVICE holds the active rule: the file is missing or never reads .active"
fi

if grep -sqE '\.active\b' "$SERVICES_REPO"; then
  fail "#4 $SERVICES_REPO has no rule (never reads .active): found $(grep -nE '\.active\b' "$SERVICES_REPO" | tr -s ' ' | tr '\n' ' ')"
else
  pass "#4 $SERVICES_REPO has no rule (never reads .active)"
fi

if grep -sqE 'export (const|let) services\b' "$SERVICES_REPO"; then
  fail "#5 the raw services list is not exported"
else
  pass "#5 the raw services list is not exported"
fi

if grep -sqE 'from "\.\./services/services\.service\.js"' src/bookings/bookings.service.ts &&
  ! grep -sqE 'services\.repository\.js"' src/bookings/bookings.service.ts; then
  pass "#6 the bookings service gets services through the services service"
else
  fail "#6 the bookings service gets services through the services service, not the repository"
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
  fail "#7 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#7 server starts"

echo
echo "--- /services: same responses as before"

request "$BASE/services"
check "#8 GET /services → 200 with the active services only" "$STATUS $(json 'b.map((x) => x.id).join(",")')" "200 s1,s2,s3"

request "$BASE/services/s1"
check "#9 GET /services/s1 → 200 with the service" "$STATUS $(json 'b.id + " " + b.name')" "200 s1 Haircut"

request "$BASE/services/s4"
check "#10 GET /services/s4 (inactive) → 404" "$STATUS $BODY" '404 {"error":"Service not found"}'

request "$BASE/services/s99"
check "#11 GET /services/s99 (unknown) → 404" "$STATUS $BODY" '404 {"error":"Service not found"}'

echo
echo "--- /bookings: same responses as before"

J="Content-Type: application/json"

request -X POST "$BASE/bookings" -H "$J" \
  -d '{"serviceId":"s4","clientName":"Layer Test","startTime":"2099-12-01T10:00:00Z"}'
check "#12 POST /bookings with the inactive service s4 → 400" "$STATUS $BODY" \
  "400 {\"error\":\"Service doesn't exist\"}"

request "$BASE/bookings"
check "#13 GET /bookings before any booking → 200 []" "$STATUS $BODY" "200 []"

request -X POST "$BASE/bookings" -H "$J" \
  -d '{"serviceId":"s3","clientName":"Layer Test","startTime":"2099-12-01T10:00:00Z"}'
ID=$(json 'b.id')
check "#14 POST /bookings with s3 → 201, end time from the s3 duration (120 min)" "$STATUS $(json 'b.endTime')" \
  "201 2099-12-01T12:00:00.000Z"

request "$BASE/bookings"
check "#15 GET /bookings → 200 with the new booking" "$STATUS $(json 'b.length + " " + b[0].id')" "200 1 $ID"

request "$BASE/bookings/$ID"
check "#16 GET /bookings/<id> → 200 with the booking" "$STATUS $(json 'b.id')" "200 $ID"

request "$BASE/bookings/no-such-id"
check "#17 GET /bookings/no-such-id → 404" "$STATUS $BODY" '404 {"error":"Booking not found"}'

sleep 0.2
if grep -qiE "error|failed" "$LOG"; then
  fail "#18 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#18 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
