#!/usr/bin/env bash
# Lesson 2.1, homework 2c: Express routing replaces router.ts.
# Checks: router.ts, routes/types.ts, getIdFromPathname and RouteProps are gone; /health uses app.get and
# /services and /bookings are mounted routers (check #5 updated in Lesson 2.2, homework 2c);
# the logger middleware logs every request; unknown routes, wrong methods and trailing slashes get the JSON 404;
# path params still work.
# Starts its own server (port 3996, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-routing.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3996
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

echo "--- Source"

[[ ! -e src/router.ts ]] && pass "#1 src/router.ts removed" || fail "#1 src/router.ts still exists"
[[ ! -e src/routes/types.ts ]] && pass "#2 src/routes/types.ts removed" || fail "#2 src/routes/types.ts still exists"

if grep -rq "getIdFromPathname" src; then
  fail "#3 getIdFromPathname removed: still found in $(grep -rl getIdFromPathname src | tr '\n' ' ')"
else
  pass "#3 getIdFromPathname removed"
fi

if grep -rq "RouteProps" src; then
  fail "#4 RouteProps removed: still found in $(grep -rl RouteProps src | tr '\n' ' ')"
else
  pass "#4 RouteProps removed"
fi

# Updated in Lesson 2.2 (homework 2c): resources are routers; only /health is registered on the app.
# Updated in Lesson 2.4 (homework 2b): the app is built in src/app.ts; server.ts only starts it.
# Updated in Lesson 2.4 (homework 2e): /health may also be a router mounted with app.use("/health", ...).
if grep -sqE 'app\.(get|use)\(\s*"/health"' src/app.ts &&
  grep -sqE 'app\.use\(\s*"/services"\s*,' src/app.ts &&
  grep -sqE 'app\.use\(\s*"/bookings"\s*,' src/app.ts; then
  pass "#5 app.ts registers /health and mounts routers at /services and /bookings"
else
  fail "#5 app.ts registers /health and mounts routers at /services and /bookings: not found"
fi

echo
echo "--- Routes"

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

req GET /health
check "#6 GET /health → 200" "$STATUS" "200"

req GET /services/s1
check "#7 GET /services/s1 → 200 with id s1" "$STATUS $(js "$BODY" 'b.id')" "200 s1"

check_404 "#8 GET /services/nope → JSON 404 from the handler" GET /services/nope '{"error":"Service not found"}'

req POST /bookings -H "Content-Type: application/json" \
  -d '{"serviceId":"s1","clientName":"Routing Test","startTime":"2099-01-01T10:00:00Z"}'
ID=$(js "$BODY" 'b.id')
check "#9 POST /bookings → 201 with Location /bookings/<id>" "$STATUS $LOCATION" "201 /bookings/$ID"

req GET "/bookings/$ID"
check "#10 GET /bookings/<id> → 200 with that id" "$STATUS $(js "$BODY" 'b.id')" "200 $ID"

check_404 "#11 GET /bookings/nope → JSON 404 from the handler" GET /bookings/nope '{"error":"Booking not found"}'

echo
echo "--- Catch-all 404"

check_404 "#12 unknown route" GET /nope '{"error":"Not found"}'
check_404 "#13 wrong method: DELETE /bookings" DELETE /bookings '{"error":"Not found"}'
check_404 "#14 wrong method: POST /services" POST /services '{"error":"Not found"}'
check_404 "#15 trailing slash: /services/s1/" GET /services/s1/ '{"error":"Not found"}'
check_404 "#16 trailing slash on a list: /services/" GET /services/ '{"error":"Not found"}'

echo
echo "--- Logger"

sleep 0.2
grep -q "GET /services/s1" "$LOG" &&
  pass "#17 a matched route is logged (GET /services/s1)" ||
  fail "#17 \"GET /services/s1\" missing from the server log"

grep -q "GET /nope" "$LOG" &&
  pass "#18 an unknown route is logged too (GET /nope)" ||
  fail "#18 \"GET /nope\" missing from the server log: the logger must run before the routes"

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
