#!/usr/bin/env bash
# Lesson 2.2, homework 2a: trailing-slash policy.
# Policy: any path that ends in "/" (except the root "/") gets the JSON 404, for every method,
# checked by one app-level middleware instead of the "strict routing" setting.
# Checks: server.ts no longer sets "strict routing" (a comment that mentions it is fine); trailing slashes on lists, items and /health
# get the JSON 404 (with or without a query string, for GET and POST); the same paths without the
# slash still work; rejected requests are still logged (the logger runs first).
# Starts its own server (port 3994, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-trailing-slash.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3994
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

# req <method> <path> [curl args...]: sets STATUS, CTYPE, BODY.
req() {
  local method="$1" path="$2" out
  shift 2
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' -X "$method" "$BASE$path" "$@")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CTYPE=$(grep -i '^content-type:' "$TMP/headers" | cut -d' ' -f2- | cut -d';' -f1 | tr -d '\r')
}

# check_404 <label> <method> <path> [curl args...]: status 404, JSON content type, body {"error":"Not found"}.
check_404() {
  local label="$1"
  shift
  req "$@"
  if [[ "$STATUS" == "404" && "$CTYPE" == "application/json" && "$BODY" == '{"error":"Not found"}' ]]; then
    pass "$label"
  else
    fail "$label: expected 404 application/json {\"error\":\"Not found\"}, got $STATUS ${CTYPE:-<no content-type>} $BODY"
  fi
}

echo "--- Source"

# Updated in Lesson 2.4 (homework 2b): the app may be built outside server.ts, so all of src/ is read.
if grep -rqE '(set|enable)\(\s*"strict routing"' src; then
  fail "#1 no \"strict routing\" setting in src/: found $(grep -rnE '(set|enable)\(\s*"strict routing"' src)"
else
  pass "#1 no \"strict routing\" setting in src/"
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

req POST /bookings -H "Content-Type: application/json" \
  -d '{"serviceId":"s1","clientName":"Slash Test","startTime":"2099-01-01T10:00:00Z"}'
ID=$(printf '%s' "$BODY" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')
if [[ "$STATUS" != "201" || -z "$ID" ]]; then
  fail "#3 setup: create a booking: expected 201 with an id, got $STATUS $BODY"
  ID="missing-id"
else
  pass "#3 setup: create a booking (id $ID)"
fi

echo
echo "--- Trailing slash → JSON 404"

check_404 "#4 GET /services/" GET /services/
check_404 "#5 GET /services/s1/" GET /services/s1/
check_404 "#6 GET /bookings/" GET /bookings/
check_404 "#7 GET /bookings/<id>/" GET "/bookings/$ID/"
check_404 "#8 GET /health/" GET /health/
check_404 "#9 a query string doesn't hide the slash: GET /services/?x=1" GET "/services/?x=1"
check_404 "#10 POST /bookings/ with a valid body" POST /bookings/ \
  -H "Content-Type: application/json" \
  -d '{"serviceId":"s1","clientName":"Slash Post","startTime":"2099-02-01T10:00:00Z"}'

req GET /bookings
if printf '%s' "$BODY" | grep -q "Slash Post"; then
  fail "#11 POST /bookings/ created nothing: a booking named \"Slash Post\" was saved"
else
  pass "#11 POST /bookings/ created nothing"
fi

echo
echo "--- Without the slash, everything still works"

req GET /health
check "#12 GET /health → 200" "$STATUS" "200"
req GET /services
check "#13 GET /services → 200" "$STATUS" "200"
req GET /services/s1
check "#14 GET /services/s1 → 200" "$STATUS" "200"
req GET /bookings
check "#15 GET /bookings → 200" "$STATUS" "200"
req GET "/bookings/$ID"
check "#16 GET /bookings/<id> → 200" "$STATUS" "200"
req GET "/services?x=1"
check "#17 a query string without a trailing slash still works: GET /services?x=1 → 200" "$STATUS" "200"

check_404 "#18 the root / still gets the JSON 404 (from the catch-all)" GET /

echo
echo "--- Logger"

sleep 0.2
grep -q "GET /services/s1/" "$LOG" &&
  pass "#19 a rejected trailing-slash request is logged (GET /services/s1/)" ||
  fail "#19 \"GET /services/s1/\" missing from the server log: the logger must run before the trailing-slash check"

if grep -qiE "error|failed" "$LOG"; then
  fail "#20 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#20 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
