#!/usr/bin/env bash
# Lesson 2.3, homework 2b: express.json() replaces readJsonBody.
# Checks: src/body.ts and readJsonBody are gone; the bookings router uses express.json();
# parser errors become our JSON responses with the same statuses and messages as before
# (400 invalid JSON, 413 over 100 KB with Connection: close), other parser client errors keep the
# parser's status (415 for an unsupported charset); no parser details leak to the client;
# the parser runs only for POST /bookings (other paths with a broken body → 404);
# client errors are not logged as failed requests; clean server log.
# Starts its own server (port 3990, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-json-parser.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3990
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

# req <method> <path> [curl args...]: sets STATUS, CTYPE, BODY, CONNECTION.
req() {
  local method="$1" path="$2" out
  shift 2
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' -X "$method" "$BASE$path" "$@")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CTYPE=$(grep -i '^content-type:' "$TMP/headers" | cut -d' ' -f2- | cut -d';' -f1 | tr -d '\r')
  CONNECTION=$(grep -i '^connection:' "$TMP/headers" | cut -d' ' -f2- | tr -d '\r')
}

# no_leak <label>: the last response body has no parser internals.
no_leak() {
  if grep -qiE 'SyntaxError|position|entity\.|node_modules|body-parser|  at ' <<< "$BODY"; then
    fail "$1: the response shows parser details: $BODY"
  else
    pass "$1"
  fi
}

J="Content-Type: application/json"
NOT_FOUND='{"error":"Not found"}'
INVALID_JSON='{"error":"Request body must be valid JSON"}'
TOO_LARGE='{"error":"Request body must be at most 102400 bytes"}'
VALID='{"serviceId":"s1","clientName":"Parser Test","startTime":"2099-05-01T10:00:00Z"}'
BIG_FILE="$TMP/big.json"
node -e 'process.stdout.write(JSON.stringify({ x: "a".repeat(200000) }))' > "$BIG_FILE"

echo "--- Source"

if [[ -e src/body.ts ]]; then
  fail "#1 src/body.ts is deleted: the file still exists"
else
  pass "#1 src/body.ts is deleted"
fi

if grep -rqE '\breadJsonBody\b' src; then
  fail "#2 readJsonBody is gone from src/: found in $(grep -rlE '\breadJsonBody\b' src | tr '\n' ' ')"
else
  pass "#2 readJsonBody is gone from src/"
fi

if grep -rqE 'express\.json\(|(^|[^.[:alnum:]_])json\(' src; then
  pass "#3 express.json() is used in src/"
else
  fail "#3 express.json() is used in src/: not found"
fi

echo
echo "--- Server"

BOOKINGS_FILE="$TMP/bookings.json" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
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
  fail "#4 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#4 server starts"

echo
echo "--- A valid body still works"

req POST /bookings -H "$J" -d "$VALID"
check "#5 POST /bookings with a valid body → 201" "$STATUS" "201"

echo
echo "--- Invalid JSON → 400, same response as before"

req POST /bookings -H "$J" -d '{"serviceId":'
check "#6 broken JSON → 400 with the same JSON message as before" "$STATUS $CTYPE $BODY" "400 application/json $INVALID_JSON"
no_leak "#7 the 400 shows no parser details"

req POST /bookings -H "$J" -d 'null'
check "#8 null → 400" "$STATUS" "400"

req POST /bookings -H "$J" -d '"hello"'
check "#9 \"hello\" → 400" "$STATUS" "400"

req POST /bookings -H "$J" -d '[]'
check "#10 [] (valid JSON, wrong shape) → 400" "$STATUS" "400"

req POST /bookings -H "$J"
check "#11 JSON header, no body → 400" "$STATUS" "400"

echo
echo "--- Over 100 KB → 413, same response as before"

req POST /bookings -H "$J" --data-binary @"$BIG_FILE"
check "#12 200 KB body → 413 with the same JSON message as before" "$STATUS $CTYPE $BODY" "413 application/json $TOO_LARGE"
check "#13 the 413 still has Connection: close" "$CONNECTION" "close"

echo
echo "--- Other parser client errors keep the parser's status"

req POST /bookings -H "Content-Type: application/json; charset=latin1" -d "$VALID"
check "#14 charset=latin1 → 415 as JSON" "$STATUS $CTYPE" "415 application/json"
no_leak "#15 the 415 shows no parser details"

echo
echo "--- The parser runs only for POST /bookings"

req POST /unknown -H "$J" -d '{"serviceId":'
check "#16 POST /unknown with broken JSON → catch-all 404" "$STATUS $BODY" "404 $NOT_FOUND"

req POST /bookings/abc -H "$J" -d '{"serviceId":'
check "#17 POST /bookings/abc with broken JSON → catch-all 404" "$STATUS $BODY" "404 $NOT_FOUND"

req GET /bookings -H "$J" -d '{"serviceId":'
check "#18 GET /bookings with a broken JSON body → 200 (GET doesn't parse a body)" "$STATUS" "200"

echo
echo "--- Logging"

sleep 0.2
if grep -q "Failed request" "$LOG"; then
  fail "#19 client errors (400, 413, 415) are not logged as failed requests: found $(grep -c 'Failed request' "$LOG") \"Failed request\" line(s)"
else
  pass "#19 client errors (400, 413, 415) are not logged as failed requests"
fi

if grep -qiE "error|failed" "$LOG"; then
  fail "#20 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#20 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
