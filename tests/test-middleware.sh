#!/usr/bin/env bash
# Lesson 2.4, homework 2a: middleware move out of server.ts into src/middleware/.
# Checks: constants.ts is deleted and require-json.ts moved; server.ts registers middleware but
# defines none inline; one module each for logger, trailing slash, not found, error handler and
# the JSON body parser; the JSON 404 body is written in one place only; MAX_BODY_BYTES,
# express.json(), isBodyParserError and bodyErrorMessage all live in middleware/json-body.ts;
# then the same responses as before for every moved piece, requests still logged, clean log.
# Starts its own server (port 3988, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-middleware.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3988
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

# request <curl args...>: sets STATUS, BODY and CONN (the Connection header, empty if none).
request() {
  local out
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' "$@")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CONN=$(grep -i '^connection:' "$TMP/headers" | cut -d' ' -f2- | tr -d '\r')
}

MW="src/middleware"
J="Content-Type: application/json"
NOT_FOUND='{"error":"Not found"}'
VALID='{"serviceId":"s1","clientName":"Middleware Test","startTime":"2099-07-01T10:00:00Z"}'
BIG_FILE="$TMP/big.json"
node -e 'process.stdout.write(JSON.stringify({ x: "a".repeat(200000) }))' > "$BIG_FILE"

echo "--- Source"

if [[ -e src/constants.ts ]]; then
  fail "#1 src/constants.ts is deleted: the file still exists"
else
  pass "#1 src/constants.ts is deleted"
fi

if [[ ! -e src/require-json.ts && -e "$MW/require-json.ts" ]]; then
  pass "#2 require-json.ts moved to $MW/"
else
  fail "#2 require-json.ts moved to $MW/: src/require-json.ts exists, or $MW/require-json.ts doesn't"
fi

MISSING=""
for f in logger trailing-slash not-found error-handler json-body; do
  [[ -e "$MW/$f.ts" ]] || MISSING="$MISSING $f.ts"
done
if [[ -z "$MISSING" ]]; then
  pass "#3 $MW/ has logger.ts, trailing-slash.ts, not-found.ts, error-handler.ts, json-body.ts"
else
  fail "#3 $MW/ has all middleware modules: missing$MISSING"
fi

# Joined into one line, so a call that Prettier split over several lines still matches.
SERVER=$(tr '\n' ' ' < src/server.ts)
if echo "$SERVER" | grep -qE 'app\.use\(\s*(\(|function|async)'; then
  fail "#4 server.ts defines no middleware inline: found app.use( with an inline function"
else
  pass "#4 server.ts defines no middleware inline (it only registers imported ones)"
fi

NOT_FOUND_COUNT=$(grep -rhoE '"Not found"' src | wc -l | tr -d ' ')
check "#5 the JSON 404 body (\"Not found\") is written in one place in src/" "$NOT_FOUND_COUNT" "1"

FILES_WITH_LIMIT=$(grep -rlE 'MAX_BODY_BYTES\s*=' src | tr '\n' ' ' | sed 's/ *$//')
FILES_WITH_PARSER=$(grep -rlE 'express\.json\(' src | tr '\n' ' ' | sed 's/ *$//')
check "#6 MAX_BODY_BYTES is defined only in $MW/json-body.ts" "$FILES_WITH_LIMIT" "$MW/json-body.ts"
check "#7 express.json( is called only in $MW/json-body.ts" "$FILES_WITH_PARSER" "$MW/json-body.ts"

if grep -qE 'function isBodyParserError' "$MW/json-body.ts" 2>/dev/null &&
  grep -qE 'function bodyErrorMessage' "$MW/json-body.ts" 2>/dev/null &&
  ! grep -rqE '\bisBodyParserError\b' src/shared/guards.ts src/guards.ts 2>/dev/null; then
  pass "#8 isBodyParserError and bodyErrorMessage are declared in $MW/json-body.ts (not in guards.ts)"
else
  fail "#8 isBodyParserError and bodyErrorMessage are declared in $MW/json-body.ts (not in guards.ts)"
fi

HANDLER=$(tr '\n' ' ' 2>/dev/null < "$MW/error-handler.ts")
if echo "$HANDLER" | grep -Eq '\(\s*_?err[a-zA-Z]*\s*(:[^,]*)?,\s*_?req[a-zA-Z]*\s*(:[^,]*)?,\s*_?res[a-zA-Z]*\s*(:[^,]*)?,\s*_?next'; then
  pass "#9 $MW/error-handler.ts has an error middleware with 4 parameters"
else
  fail "#9 $MW/error-handler.ts has an error middleware with 4 parameters: not found"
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
  fail "#10 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#10 server starts"

echo
echo "--- Same responses from the moved middleware"

request "$BASE/services/"
check "#11 trailing slash: GET /services/ → JSON 404" "$STATUS $BODY" "404 $NOT_FOUND"

request "$BASE/unknown"
check "#12 catch-all: GET /unknown → JSON 404" "$STATUS $BODY" "404 $NOT_FOUND"

request -X POST "$BASE/bookings" -H "Content-Type: text/plain" -d "hello"
check "#13 requireJson: POST /bookings with text/plain → 415" "$STATUS $BODY" \
  '415 {"error":"Content-Type must be application/json"}'

request -X POST "$BASE/bookings" -H "$J" -d '{"serviceId":'
check "#14 error handler: broken JSON → 400" "$STATUS $BODY" \
  '400 {"error":"Request body must be valid JSON"}'

request -X POST "$BASE/bookings" -H "$J" --data-binary "@$BIG_FILE"
check "#15 error handler: 200 KB body → 413 with the limit and Connection: close" "$STATUS $BODY $CONN" \
  '413 {"error":"Request body must be at most 102400 bytes"} close'

request -X POST "$BASE/bookings" -H "$J" -d "$VALID"
check "#16 valid POST /bookings → 201" "$STATUS" "201"

sleep 0.2
if grep -q "GET /services/" "$LOG" && grep -q "GET /unknown" "$LOG" && grep -q "POST /bookings" "$LOG"; then
  pass "#17 logger: requests are logged, rejected ones too"
else
  fail "#17 logger: requests are logged, rejected ones too: missing lines in the log"
fi

if grep -qiE "error|failed" "$LOG"; then
  fail "#18 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#18 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
