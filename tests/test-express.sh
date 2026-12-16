#!/usr/bin/env bash
# Lesson 2.1, homework 2a: the server runs on an Express app.
# Checks: Express is installed and imported, no X-Powered-By header,
# POST still works (readJsonBody reads the stream), graceful shutdown on SIGTERM and SIGINT.
# Starts its own server (port 3998, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-express.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3998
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

# start_server: starts the server with a temp bookings file, waits until /health answers.
start_server() {
  BOOKINGS_FILE="$TMP/bookings.json" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
  PID=$!
  for _ in $(seq 1 100); do
    if curl -s -o /dev/null "$BASE/health"; then
      return 0
    fi
    if ! kill -0 "$PID" 2>/dev/null; then
      PID=""
      return 1
    fi
    sleep 0.1
  done
  return 1
}

# check_shutdown <signal>: sends the signal, expects exit code 0 within 5 s and "Server closed" in the log.
check_shutdown() {
  local signal="$1" code=""
  kill -s "$signal" "$PID"
  for _ in $(seq 1 50); do
    if ! kill -0 "$PID" 2>/dev/null; then
      wait "$PID"
      code=$?
      break
    fi
    sleep 0.1
  done
  if [[ -z "$code" ]]; then
    fail "$signal: server still running after 5 s"
    kill -9 "$PID" 2>/dev/null
    wait "$PID" 2>/dev/null
  elif [[ "$code" != "0" ]]; then
    fail "$signal: exit code $code, expected 0"
  elif ! grep -q "Server closed" "$LOG"; then
    fail "$signal: exit code 0, but \"Server closed\" is missing from the log"
  else
    pass "$signal: graceful shutdown (exit 0, \"Server closed\" logged)"
  fi
  PID=""
}

# has_powered_by <curl args...>: prints "yes" if the response has an X-Powered-By header.
has_powered_by() {
  if curl -s -D - -o /dev/null "$@" | grep -qi '^x-powered-by:'; then
    echo yes
  else
    echo no
  fi
}

echo "--- Setup"

DEP=$(node -e 'const p = require("./package.json"); process.stdout.write(p.dependencies?.express ?? "<missing>")')
if [[ "$DEP" == *5.* ]]; then
  pass "#1 express ${DEP} in dependencies"
else
  fail "#1 express 5 in dependencies: got $DEP"
fi

TYPES=$(node -e 'const p = require("./package.json"); process.stdout.write(p.devDependencies?.["@types/express"] ?? "<missing>")')
if [[ "$TYPES" != "<missing>" ]]; then
  pass "#2 @types/express ${TYPES} in devDependencies"
else
  fail "#2 @types/express in devDependencies: missing"
fi

# Updated in Lesson 2.4 (homework 2b): the app is built in src/app.ts; server.ts only starts it.
if grep -sEq "from ['\"]express['\"]" src/app.ts; then
  pass "#3 src/app.ts imports express"
else
  fail "#3 src/app.ts imports express: no import found"
fi

echo
echo "--- Running server"

if ! start_server; then
  fail "#4 server starts and answers /health"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#4 server starts and answers /health"

[[ $(has_powered_by "$BASE/health") == no ]] &&
  pass "#5 no X-Powered-By on GET /health" ||
  fail "#5 X-Powered-By present on GET /health"

[[ $(has_powered_by "$BASE/nope") == no ]] &&
  pass "#6 no X-Powered-By on an unknown route" ||
  fail "#6 X-Powered-By present on an unknown route"

STATUS=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/bookings" \
  -H "Content-Type: application/json" \
  -d '{"serviceId":"s1","clientName":"Express Test","startTime":"2099-01-01T10:00:00Z"}')
[[ "$STATUS" == "201" ]] &&
  pass "#7 POST /bookings still 201 (body read through Express)" ||
  fail "#7 POST /bookings: expected 201, got $STATUS"

[[ $(has_powered_by -X POST "$BASE/bookings" -H "Content-Type: application/json" \
  -d '{"serviceId":"s1","clientName":"Express Test","startTime":"2099-01-01T11:00:00Z"}') == no ]] &&
  pass "#8 no X-Powered-By on POST /bookings" ||
  fail "#8 X-Powered-By present on POST /bookings"

echo
echo "--- Graceful shutdown"

check_shutdown TERM
if start_server; then
  check_shutdown INT
else
  fail "INT: server did not start again"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
