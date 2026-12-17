#!/usr/bin/env bash
# Lesson 2.4, homework 2d: createBooking throws a domain error (BusinessRuleError) instead of
# HttpError; the error middleware maps it to 400. HttpError is deleted (nothing throws it any more).
# Checks: http-error.ts and every HttpError are gone; business-rule-error.ts has the class and no
# HTTP status; bookings.ts throws it and names no status code; the error middleware maps it;
# the business-rule 400s are byte-for-byte the same and not logged; a script that calls
# createBooking directly (no HTTP) gets a BusinessRuleError without a status property.
# Starts its own server (port 3986, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-domain-error.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3986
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

# post <json body>: POST /bookings with the JSON header; sets STATUS, CTYPE, BODY.
post() {
  local out
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' -X POST "$BASE/bookings" \
    -H "Content-Type: application/json" -d "$1")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CTYPE=$(grep -i '^content-type:' "$TMP/headers" | cut -d' ' -f2- | tr -d '\r')
}

# Updated in Lesson 2.4 (homework 2e): feature folders.
RULE_FILE="src/shared/business-rule-error.ts"
SERVICE_FILE="src/bookings/bookings.service.ts"

echo "--- Source"

if [[ -e src/http-error.ts ]]; then
  fail "#1 src/http-error.ts is deleted: the file still exists"
else
  pass "#1 src/http-error.ts is deleted"
fi

if grep -rqwE 'HttpError' src; then
  fail "#2 HttpError is gone from src/: found in $(grep -rlwE 'HttpError' src | tr '\n' ' ')"
else
  pass "#2 HttpError is gone from src/"
fi

if grep -sqE 'export class BusinessRuleError extends Error' "$RULE_FILE"; then
  pass "#3 $RULE_FILE exports class BusinessRuleError extends Error"
else
  fail "#3 $RULE_FILE exports class BusinessRuleError extends Error: not found"
fi

if [[ -e "$RULE_FILE" ]] && ! grep -qwE 'status' "$RULE_FILE"; then
  pass "#4 BusinessRuleError has no HTTP status"
else
  fail "#4 BusinessRuleError has no HTTP status: $RULE_FILE is missing or mentions status"
fi

RULE_THROWS=$(grep -scE 'new BusinessRuleError\(' "$SERVICE_FILE")
RULE_THROWS=${RULE_THROWS:-0}
check "#5 createBooking throws BusinessRuleError for both rules" "$RULE_THROWS" "2"

if grep -sqE '\b(400|404|409|422)\b' "$SERVICE_FILE"; then
  fail "#6 the bookings service names no HTTP status code: found $(grep -nE '\b(400|404|409|422)\b' "$SERVICE_FILE" | tr -s ' ')"
else
  pass "#6 the bookings service names no HTTP status code"
fi

if grep -sqE 'instanceof[[:space:]]+BusinessRuleError' src/middleware/error-handler.ts; then
  pass "#7 the error middleware maps BusinessRuleError"
else
  fail "#7 the error middleware maps BusinessRuleError: no instanceof BusinessRuleError in src/middleware/error-handler.ts"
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
  fail "#8 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#8 server starts"

echo
echo "--- Business-rule errors: the same JSON 400s as before"

JSON="application/json; charset=utf-8"

post '{"serviceId":"s99","clientName":"Rule Test","startTime":"2099-10-01T10:00:00Z"}'
check "#9 unknown service → 400, same body" "$STATUS $CTYPE $BODY" \
  "400 $JSON {\"error\":\"Service doesn't exist\"}"

post '{"serviceId":"s4","clientName":"Rule Test","startTime":"2099-10-01T10:00:00Z"}'
check "#10 inactive service (s4) → 400, same body" "$STATUS $BODY" \
  "400 {\"error\":\"Service doesn't exist\"}"

post '{"serviceId":"s1","clientName":"Rule Test","startTime":"2020-01-01T10:00:00Z"}'
check "#11 start time in the past → 400, same body" "$STATUS $CTYPE $BODY" \
  "400 $JSON {\"error\":\"Start time must be in the future\"}"

post '{"serviceId":"s1","clientName":"Rule Test","startTime":"2099-10-01T10:00:00Z"}'
check "#12 valid booking → 201" "$STATUS" "201"

sleep 0.2
if grep -qiE "error|failed" "$LOG"; then
  fail "#13 business-rule errors are not logged (clean server log): found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#13 business-rule errors are not logged (clean server log)"
fi

echo
echo "--- The service without HTTP"

cat > "$TMP/call-service.mts" <<EOF
import { createBookingsRepository } from "$PWD/src/bookings/bookings.repository.ts";
import { createBookingsService } from "$PWD/$SERVICE_FILE";
import { BusinessRuleError } from "$PWD/$RULE_FILE";

// Updated in Lesson 2.4 (homework 2h): the service is built from a repository, as in server.ts.
const bookingsService = createBookingsService(
  createBookingsRepository("$TMP/script/bookings.json"),
);

try {
  await bookingsService.createBooking({
    serviceId: "s99",
    clientName: "Script Test",
    startTime: "2099-10-01T10:00:00Z",
  });
  console.log("result: created");
} catch (err) {
  console.log(
    "result:",
    err instanceof BusinessRuleError,
    err instanceof Error ? err.name : typeof err,
    typeof err === "object" && err !== null && "status" in err,
  );
}
EOF

SCRIPT_OUT=$(BOOKINGS_FILE="$TMP/script/bookings.json" "$TSX" "$TMP/call-service.mts" 2>&1)
check "#14 createBooking called from a script: a BusinessRuleError named BusinessRuleError, no status" \
  "$(grep '^result:' <<< "$SCRIPT_OUT")" "result: true BusinessRuleError false"

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
