#!/usr/bin/env bash
# Lesson 2.1, homework 2d: res.status().json() replaces sendJson.
# Checks: http-helpers.ts and sendJson are gone; every kind of response (200, 201, 400, 404, 413, 415, 500)
# is JSON sent by res.json: Content-Type with charset, Content-Length and an ETag;
# Location and Connection: close are still set where they were.
# Starts its own server (port 3995, temp files only): your dev server and data/ are never touched.
# Usage: bash tests/test-json.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3995
BASE="http://localhost:$PORT"
TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
LOG="$TMP/server.log"
DATA_DIR="$TMP/data"
BIG_FILE="$TMP/big.txt"
J="Content-Type: application/json"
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

header() { grep -i "^$1:" "$TMP/headers" | head -1 | cut -d' ' -f2- | tr -d '\r'; }

# res_json <label> <expected status> <curl args...>
# Expects the status, Content-Type "application/json; charset=utf-8", a Content-Length and an ETag.
res_json() {
  local label="$1" expected="$2" out status ctype problems=""
  shift 2
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' "$@")
  BODY="${out%$'\n'*}"
  status="${out##*$'\n'}"
  ctype=$(header content-type)
  [[ "$status" != "$expected" ]] && problems+=" status $status (expected $expected);"
  [[ "$ctype" != "application/json; charset=utf-8" ]] && problems+=" Content-Type '${ctype}';"
  [[ -z "$(header content-length)" ]] && problems+=" no Content-Length;"
  [[ -z "$(header etag)" ]] && problems+=" no ETag;"
  if [[ -z "$problems" ]]; then
    pass "$label"
  else
    fail "$label:$problems"
  fi
}

# check <label> <actual> <expected>
check() {
  if [[ "$2" == "$3" ]]; then
    pass "$1"
  else
    fail "$1: expected $3, got $2"
  fi
}

echo "--- Source"

[[ ! -e src/http-helpers.ts ]] && pass "#1 src/http-helpers.ts removed" || fail "#1 src/http-helpers.ts still exists"

if grep -rq "sendJson" src; then
  fail "#2 sendJson removed: still found in $(grep -rl sendJson src | tr '\n' ' ')"
else
  pass "#2 sendJson removed"
fi

echo
echo "--- Every response is sent by res.json"

mkdir -p "$DATA_DIR"
BOOKINGS_FILE="$DATA_DIR/bookings.json" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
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
  fail "#3 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi

res_json "#3  GET /health → 200" 200 "$BASE/health"
res_json "#4  GET /services → 200" 200 "$BASE/services"
res_json "#5  GET /services/s1 → 200" 200 "$BASE/services/s1"
res_json "#6  GET /services/nope → 404 (handler)" 404 "$BASE/services/nope"
res_json "#7  GET /bookings → 200" 200 "$BASE/bookings"
res_json "#8  GET /bookings/nope → 404 (handler)" 404 "$BASE/bookings/nope"
res_json "#9  GET /nope → 404 (catch-all)" 404 "$BASE/nope"

res_json "#10 POST /bookings valid → 201" 201 -X POST "$BASE/bookings" -H "$J" \
  -d '{"serviceId":"s1","clientName":"JSON Test","startTime":"2099-01-01T10:00:00Z"}'
LOCATION=$(header location)
ID=$(printf '%s' "$BODY" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')
check "#11 Location header still set" "$LOCATION" "/bookings/$ID"

res_json "#12 POST /bookings wrong shape → 400" 400 -X POST "$BASE/bookings" -H "$J" -d '{"serviceId":"s1"}'
res_json "#13 POST /bookings invalid JSON → 400" 400 -X POST "$BASE/bookings" -H "$J" -d '{bad'

res_json "#14 POST /bookings no JSON header → 415" 415 -X POST "$BASE/bookings" -d '{"serviceId":"s1"}'
check "#15 415 still has Connection: close" "$(header connection)" "close"

head -c 200000 /dev/zero | tr '\0' 'a' > "$BIG_FILE"
res_json "#16 POST /bookings over 100 KB → 413" 413 -X POST "$BASE/bookings" -H "$J" --data-binary @"$BIG_FILE"
check "#17 413 still has Connection: close" "$(header connection)" "close"

# Replace the data folder with a plain file: the next save fails and reaches the error middleware.
rm -rf "$DATA_DIR"
touch "$DATA_DIR"
res_json "#18 POST /bookings when the write fails → 500 (error middleware)" 500 -X POST "$BASE/bookings" -H "$J" \
  -d '{"serviceId":"s1","clientName":"JSON Test","startTime":"2099-01-01T11:00:00Z"}'
check "#19 500 body is still the generic error" "$BODY" '{"error":"Something went wrong"}'

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
