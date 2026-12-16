#!/usr/bin/env bash
# Lesson 2.3, homework 2c: HttpError responses move from the handlers into the error middleware.
# Checks: no handler in src/routes catches HttpError any more; HttpError has no closeConnection
# (nothing uses it since 2b); the business-rule errors from createBooking get the same JSON 400s
# as before and are not logged as failed requests; an unexpected error (a failed file write)
# still ends as the logged generic JSON 500; clean server log for the client errors.
# Starts its own server (port 3989, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-http-error.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3989
BASE="http://localhost:$PORT"
TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
DATA_DIR="$TMP/data"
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

# post <json body>: POST /bookings with the JSON header; sets STATUS, CTYPE, BODY.
post() {
  local out
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' -X POST "$BASE/bookings" \
    -H "Content-Type: application/json" -d "$1")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CTYPE=$(grep -i '^content-type:' "$TMP/headers" | cut -d' ' -f2- | cut -d';' -f1 | tr -d '\r')
}

echo "--- Source"

# Updated in Lesson 2.4 (homework 2e): src/routes/ is gone (feature folders), so all of src/ is read.
if grep -rqE 'instanceof[[:space:]]+HttpError' src --exclude-dir=middleware; then
  fail "#1 no handler catches HttpError: found $(grep -rnE 'instanceof[[:space:]]+HttpError' src --exclude-dir=middleware | tr -s ' ' | tr '\n' ' ')"
else
  pass "#1 no handler catches HttpError"
fi

if grep -rqE '\bcloseConnection\b' src; then
  fail "#2 closeConnection is gone from src/: found in $(grep -rlE '\bcloseConnection\b' src | tr '\n' ' ')"
else
  pass "#2 closeConnection is gone from src/"
fi

echo
echo "--- Server"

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
pass "#3 server starts"

echo
echo "--- Business-rule errors: same JSON 400s as before"

post '{"serviceId":"s1","clientName":"Rule Test","startTime":"2099-06-01T10:00:00Z"}'
check "#4 valid booking → 201" "$STATUS" "201"

post '{"serviceId":"s99","clientName":"Rule Test","startTime":"2099-06-01T10:00:00Z"}'
check "#5 unknown service → 400 with the same message" "$STATUS $CTYPE $BODY" \
  '400 application/json {"error":"Service doesn'"'"'t exist"}'

post '{"serviceId":"s4","clientName":"Rule Test","startTime":"2099-06-01T10:00:00Z"}'
check "#6 inactive service (s4) → 400 with the same message" "$STATUS $BODY" \
  '400 {"error":"Service doesn'"'"'t exist"}'

post '{"serviceId":"s1","clientName":"Rule Test","startTime":"2020-01-01T10:00:00Z"}'
check "#7 start time in the past → 400 with the same message" "$STATUS $CTYPE $BODY" \
  '400 application/json {"error":"Start time must be in the future"}'

sleep 0.2
if grep -q "Failed request" "$LOG"; then
  fail "#8 business-rule errors are not logged as failed requests: found $(grep -c 'Failed request' "$LOG") line(s)"
else
  pass "#8 business-rule errors are not logged as failed requests"
fi

if grep -qiE "error|failed" "$LOG"; then
  fail "#9 clean server log after the client errors: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#9 clean server log after the client errors"
fi

echo
echo "--- An unexpected error still ends as the generic 500"

# Replace the data folder with a plain file: any write into it now fails.
rm -rf "$DATA_DIR"
touch "$DATA_DIR"

post '{"serviceId":"s1","clientName":"Rule Test","startTime":"2099-06-02T10:00:00Z"}'
check "#10 POST when the write fails → generic JSON 500" "$STATUS $CTYPE $BODY" \
  '500 application/json {"error":"Something went wrong"}'

sleep 0.2
if grep -q "Failed request" "$LOG"; then
  pass "#11 the unexpected error is logged as a failed request"
else
  fail "#11 the unexpected error is logged as a failed request: no \"Failed request\" line in the log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
