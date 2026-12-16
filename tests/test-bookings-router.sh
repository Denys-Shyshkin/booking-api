#!/usr/bin/env bash
# Lesson 2.2, homework 2c: /bookings routes move into an express.Router mounted at /bookings.
# Checks: server.ts registers no /bookings routes itself and mounts a router at /bookings;
# src/bookings/bookings.router.ts (src/routes/bookings.ts before Lesson 2.4) creates the router, its paths don't repeat "/bookings", and it has no strict option
# (trailing slashes are handled by the app-level middleware from 2a);
# every /bookings response is the same as before (list, create with Location, read, 400/415, 404s,
# trailing slashes, extra segments, wrong methods); requests are still logged with the full path.
# Starts its own server (port 3992, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-bookings-router.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3992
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

# req <method> <path> [curl args...]: sets STATUS, CTYPE, BODY, LOCATION.
req() {
  local method="$1" path="$2" out
  shift 2
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' -X "$method" "$BASE$path" "$@")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CTYPE=$(grep -i '^content-type:' "$TMP/headers" | cut -d' ' -f2- | cut -d';' -f1 | tr -d '\r')
  LOCATION=$(grep -i '^location:' "$TMP/headers" | cut -d' ' -f2- | tr -d '\r')
}

# check_404 <label> <method> <path> <expected body>: status 404, JSON content type, exact body.
check_404() {
  req "$2" "$3"
  if [[ "$STATUS" == "404" && "$CTYPE" == "application/json" && "$BODY" == "$4" ]]; then
    pass "$1"
  else
    fail "$1: expected 404 application/json $4, got $STATUS ${CTYPE:-<no content-type>} $BODY"
  fi
}

# js <json> <expression>: evaluates a JS expression with the parsed JSON as `b`.
js() {
  printf '%s' "$1" | node -e '
    let s = "";
    process.stdin.on("data", (d) => (s += d)).on("end", () => {
      let b;
      try { b = JSON.parse(s); } catch { process.stdout.write("<not json>"); return; }
      let v;
      try { v = eval(process.argv[1]); } catch { process.stdout.write("<error>"); return; }
      process.stdout.write(v === undefined ? "<missing>" : String(v));
    });' "$2"
}

NOT_FOUND='{"error":"Not found"}'
BOOKING_NOT_FOUND='{"error":"Booking not found"}'
J="Content-Type: application/json"
ROUTE_ON_BOOKINGS='\.(get|post|put|patch|delete)\(\s*["'"'"'`]/bookings'

echo "--- Source"

# Updated in Lesson 2.4 (homework 2b): the app is built in src/app.ts; server.ts only starts it.
if grep -sqE 'app\.(get|post|put|patch|delete)\("/bookings' src/app.ts; then
  fail "#1 app.ts registers no /bookings routes itself: found $(grep -sE 'app\.(get|post|put|patch|delete)\("/bookings' src/app.ts | tr -s ' ' | tr '\n' ' ')"
else
  pass "#1 app.ts registers no /bookings routes itself"
fi

if grep -sqE 'app\.use\(\s*"/bookings"\s*,' src/app.ts; then
  pass "#2 app.ts mounts a router with app.use(\"/bookings\", ...)"
else
  fail "#2 app.ts mounts a router with app.use(\"/bookings\", ...): not found"
fi

# Updated in Lesson 2.4 (homework 2e): feature folders; the router lives in src/bookings/bookings.router.ts.
ROUTER_FILE="src/bookings/bookings.router.ts"
if grep -sqE 'Router\(' $ROUTER_FILE; then
  pass "#3 $ROUTER_FILE creates a router"
else
  fail "#3 $ROUTER_FILE creates a router: no Router( found"
fi

if grep -sqE "$ROUTE_ON_BOOKINGS" $ROUTER_FILE; then
  fail "#4 router paths don't repeat the mount path: found $(grep -E "$ROUTE_ON_BOOKINGS" $ROUTER_FILE | tr -s ' ' | tr '\n' ' ')"
else
  pass "#4 router paths don't repeat the mount path"
fi

if grep -sqE 'strict\s*:' $ROUTER_FILE; then
  fail "#5 no strict option in the router (the 2a middleware handles trailing slashes): found $(grep -E 'strict\s*:' $ROUTER_FILE)"
else
  pass "#5 no strict option in the router"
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
  fail "#6 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi
pass "#6 server starts"

echo
echo "--- Routes in the router"

req GET /bookings
check "#7 GET /bookings → 200 with an empty list" "$STATUS $BODY" "200 []"

req POST /bookings -H "$J" \
  -d '{"serviceId":"s1","clientName":"Router Test","startTime":"2099-03-01T10:00:00Z"}'
ID=$(js "$BODY" 'b.id')
check "#8 POST /bookings → 201" "$STATUS" "201"
check "#9 Location is the full path /bookings/<id>" "$LOCATION" "/bookings/$ID"

req GET "/bookings/$ID"
check "#10 GET /bookings/<id> → 200 with that id" "$STATUS $(js "$BODY" 'b.id')" "200 $ID"

req GET /bookings
check "#11 GET /bookings → the new booking is in the list" "$STATUS $(js "$BODY" 'b.length')" "200 1"

check_404 "#12 GET /bookings/nope → handler's 404" GET /bookings/nope "$BOOKING_NOT_FOUND"

req POST /bookings -H "$J" -d '{"serviceId":"s1"}'
check "#13 POST /bookings with an invalid body → 400" "$STATUS" "400"

req POST /bookings -d '{"serviceId":"s1"}'
check "#14 POST /bookings without the JSON Content-Type → 415" "$STATUS" "415"

echo
echo "--- Paths the router must not answer → catch-all JSON 404"

check_404 "#15 GET /bookings/ (trailing slash on the list)" GET /bookings/ "$NOT_FOUND"
check_404 "#16 GET /bookings/<id>/ (trailing slash on an item)" GET "/bookings/$ID/" "$NOT_FOUND"
check_404 "#17 GET /bookings/<id>/extra (extra segment)" GET "/bookings/$ID/extra" "$NOT_FOUND"
check_404 "#18 GET /bookings//<id> (double slash)" GET "/bookings//$ID" "$NOT_FOUND"
check_404 "#19 GET /bookingsX (prefix without a slash)" GET /bookingsX "$NOT_FOUND"
check_404 "#20 POST /bookings/<id> (wrong method on an item)" POST "/bookings/$ID" "$NOT_FOUND"
check_404 "#21 DELETE /bookings (wrong method)" DELETE /bookings "$NOT_FOUND"

echo
echo "--- Unchanged behavior"

req GET /BOOKINGS
check "#22 GET /BOOKINGS → 200 (matching still ignores case, as before)" "$STATUS" "200"

req GET /health
check "#23 GET /health still → 200" "$STATUS" "200"

req GET /services/s1
check "#24 GET /services/s1 still → 200" "$STATUS" "200"

echo
echo "--- Logger"

sleep 0.2
grep -q "GET /bookings/$ID/extra" "$LOG" &&
  pass "#25 requests are logged with the full path (GET /bookings/<id>/extra)" ||
  fail "#25 \"GET /bookings/$ID/extra\" missing from the server log: the logger must log the full path"

if grep -qiE "error|failed" "$LOG"; then
  fail "#26 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#26 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
