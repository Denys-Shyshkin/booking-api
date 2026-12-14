#!/usr/bin/env bash
# Lesson 2.3, homework 2a: the 415 check moves out of readJsonBody into a requireJson middleware
# registered only on POST /bookings.
# Checks: src/body.ts no longer reads the Content-Type header; a body of another type → 415 with the
# same JSON body and Connection: close as before; JSON with a charset or in upper case still creates
# a booking; a request with no body is not a 415 (it reaches the body checks → 400); requests that
# don't match POST /bookings are never answered with 415 (unknown paths, wrong methods, trailing slash,
# GET with a body); requests are still logged; clean server log.
# Starts its own server (port 3991, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-require-json.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3991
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

NOT_FOUND='{"error":"Not found"}'
WRONG_TYPE='{"error":"Content-Type must be application/json"}'
VALID='{"serviceId":"s1","clientName":"Type Test","startTime":"2099-04-01T10:00:00Z"}'

echo "--- Source"

if grep -qiE 'headers\s*\[\s*["'"'"'`]content-type' src/body.ts; then
  fail "#1 src/body.ts no longer reads the Content-Type header: found $(grep -iE 'headers\s*\[\s*["'"'"'`]content-type' src/body.ts | tr -s ' ')"
else
  pass "#1 src/body.ts no longer reads the Content-Type header"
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
  fail "#2 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#2 server starts"

echo
echo "--- A body of another type → 415, same response as before"

req POST /bookings -H "Content-Type: text/plain" -d "$VALID"
check "#3 POST /bookings, Content-Type: text/plain → 415" "$STATUS" "415"
check "#4 the 415 is JSON with the same message as before" "$CTYPE $BODY" "application/json $WRONG_TYPE"
check "#5 the 415 still has Connection: close" "$CONNECTION" "close"

req POST /bookings -d "$VALID"
check "#6 POST /bookings with no -H (curl sends the form type) → 415" "$STATUS" "415"

req POST /bookings -H "Content-Type: application/vnd.api+json" -d "$VALID"
check "#7 POST /bookings, Content-Type: application/vnd.api+json → 415" "$STATUS" "415"

echo
echo "--- JSON in other spellings still creates a booking"

req POST /bookings -H "Content-Type: application/json; charset=utf-8" -d "$VALID"
check "#8 Content-Type: application/json; charset=utf-8 → 201" "$STATUS" "201"

req POST /bookings -H "Content-Type: APPLICATION/JSON" -d "$VALID"
check "#9 Content-Type: APPLICATION/JSON → 201" "$STATUS" "201"

echo
echo "--- No body is not a 415: the body checks answer it"

req POST /bookings -H "Content-Type: application/json"
check "#10 JSON header, no body → 400" "$STATUS" "400"

req POST /bookings
check "#11 no header, no body → 400 (was 415 before 2a)" "$STATUS" "400"

echo
echo "--- Only POST /bookings checks the type: everything else is answered as before"

req POST /bookings/abc -H "Content-Type: text/plain" -d 'hello'
check "#12 POST /bookings/abc with a text body → catch-all 404" "$STATUS $BODY" "404 $NOT_FOUND"

req PUT /bookings -H "Content-Type: text/plain" -d 'hello'
check "#13 PUT /bookings with a text body → catch-all 404" "$STATUS $BODY" "404 $NOT_FOUND"

req POST /unknown -H "Content-Type: text/plain" -d 'hello'
check "#14 POST /unknown with a text body → catch-all 404" "$STATUS $BODY" "404 $NOT_FOUND"

req POST /bookings/ -H "Content-Type: text/plain" -d 'hello'
check "#15 POST /bookings/ (trailing slash) with a text body → 404" "$STATUS $BODY" "404 $NOT_FOUND"

req GET /bookings -H "Content-Type: text/plain" -d 'hello'
check "#16 GET /bookings with a text body → 200 (GET doesn't read a body)" "$STATUS" "200"

req GET /health -H "Content-Type: text/plain" -d 'hello'
check "#17 GET /health with a text body → 200" "$STATUS" "200"

echo
echo "--- Logger"

sleep 0.2
grep -q "POST /bookings/abc" "$LOG" &&
  pass "#18 rejected and unmatched requests are still logged (POST /bookings/abc)" ||
  fail "#18 \"POST /bookings/abc\" missing from the server log"

if grep -qiE "error|failed" "$LOG"; then
  fail "#19 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#19 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
