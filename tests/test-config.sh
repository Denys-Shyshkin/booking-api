#!/usr/bin/env bash
# Lesson 2.4, homework 2c: src/config.ts reads PORT and BOOKINGS_FILE once, validates them and
# exports a typed config; nothing else in src/ reads process.env.
# Checks: config.ts exists and is the only reader of process.env; server.ts uses it (and passes the
# file path to the bookings repository); valid values work (the port the server listens on, the
# file bookings are saved to);
# bad values stop the start: the process exits with an error that names the variable, without
# "Listening" and without a socket file named after the bad PORT.
# Starts its own server (port 3987, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-config.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3987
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

# expect_rejected <label> <variable name> <env assignments...>
# Starts the server with the given environment and waits up to 5 s for it to exit on its own.
# Passes if it exited with a non-zero code, never printed "Listening", and its output names the variable.
expect_rejected() {
  local label="$1" name="$2"
  shift 2
  env "$@" "$TSX" src/server.ts > "$TMP/bad.log" 2>&1 &
  local pid=$! exited=no code=""
  for _ in $(seq 1 50); do
    if ! kill -0 "$pid" 2>/dev/null; then
      exited=yes
      break
    fi
    sleep 0.1
  done
  if [[ "$exited" == yes ]]; then
    wait "$pid"
    code=$?
  else
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
  fi

  if [[ "$exited" != yes ]]; then
    fail "$label: the server is still running after 5 s (the bad value was accepted)"
  elif [[ "$code" -eq 0 ]]; then
    fail "$label: exited with code 0, expected an error"
  elif grep -q "Listening" "$TMP/bad.log"; then
    fail "$label: printed \"Listening\" before failing"
  elif ! grep -q "$name" "$TMP/bad.log"; then
    fail "$label: the error doesn't name $name: $(grep -m1 -iE 'error' "$TMP/bad.log")"
  else
    pass "$label"
  fi
}

echo "--- Source"

if grep -sqE 'export const config\s*=|export function (loadConfig|readConfig)\(' src/config.ts; then
  pass "#1 src/config.ts exports the config"
else
  fail "#1 src/config.ts exports the config: src/config.ts is missing or has no export const config"
fi

ENV_FILES=$(grep -rlE 'process\.env' src | tr '\n' ' ' | sed 's/ *$//')
check "#2 process.env is read only in src/config.ts" "$ENV_FILES" "src/config.ts"

# Updated in Lesson 2.4 (homework 2h): the repository gets the file path as an argument, so only
# server.ts (the composition root) imports the config.
REPO_FILE="src/bookings/bookings.repository.ts"
if grep -qE 'from "\./config\.js"' src/server.ts && ! grep -sqE 'config\.js"' "$REPO_FILE"; then
  pass "#3 server.ts imports the config and $REPO_FILE doesn't"
else
  fail "#3 server.ts imports the config and $REPO_FILE doesn't: check both imports"
fi

echo
echo "--- Valid values"

DATA_FILE="$TMP/custom/bookings.json"
BOOKINGS_FILE="$DATA_FILE" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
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
  fail "#4 PORT=$PORT: server starts and answers /health"
  echo "Server log:"
  cat "$LOG"
else
  pass "#4 PORT=$PORT: server starts and answers /health"

  if grep -q "localhost:$PORT" "$LOG"; then
    pass "#5 the startup line shows port $PORT"
  else
    fail "#5 the startup line shows port $PORT: $(grep -m1 Listening "$LOG")"
  fi

  OUT=$(curl -s -w $'\n%{http_code}' -X POST "$BASE/bookings" -H "Content-Type: application/json" \
    -d '{"serviceId":"s1","clientName":"Config Test","startTime":"2099-09-01T10:00:00Z"}')
  STATUS="${OUT##*$'\n'}"
  BODY="${OUT%$'\n'*}"
  ID=$(printf '%s' "$BODY" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{try{process.stdout.write(JSON.parse(s).id??"")}catch{}})')
  if [[ "$STATUS" == 201 && -n "$ID" ]] && grep -q "$ID" "$DATA_FILE" 2>/dev/null; then
    pass "#6 BOOKINGS_FILE: a new booking is saved to the configured file"
  else
    fail "#6 BOOKINGS_FILE: a new booking is saved to the configured file (status $STATUS, file exists: $([[ -e $DATA_FILE ]] && echo yes || echo no))"
  fi
fi

kill "$PID" 2>/dev/null
wait "$PID" 2>/dev/null
PID=""

if grep -qiE "error|failed" "$LOG"; then
  fail "#7 clean server log with valid values: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#7 clean server log with valid values"
fi

echo
echo "--- Bad values stop the start"

BAD_DATA="BOOKINGS_FILE=$TMP/bad/bookings.json"
expect_rejected "#8 PORT=abc → exits with an error naming PORT" PORT PORT=abc "$BAD_DATA"
expect_rejected "#9 PORT=70000 → exits with an error naming PORT" PORT PORT=70000 "$BAD_DATA"
expect_rejected "#10 PORT=0 → exits with an error naming PORT" PORT PORT=0 "$BAD_DATA"
expect_rejected "#11 PORT= (set but empty) → exits with an error naming PORT" PORT PORT= "$BAD_DATA"
expect_rejected "#12 PORT=3000.5 → exits with an error naming PORT" PORT PORT=3000.5 "$BAD_DATA"
expect_rejected "#13 BOOKINGS_FILE= (set but empty) → exits with an error naming BOOKINGS_FILE" BOOKINGS_FILE PORT=$PORT BOOKINGS_FILE=

if [[ -e abc ]]; then
  fail "#14 no socket file named abc was created in the repo folder (delete it: rm abc)"
else
  pass "#14 no socket file named abc was created in the repo folder"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
