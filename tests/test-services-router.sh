#!/usr/bin/env bash
# Lesson 2.2, homework 2b: /services routes move into an express.Router mounted at /services.
# Checks: server.ts registers no /services routes itself and mounts a router at /services;
# src/services/services.router.ts (src/routes/services.ts before Lesson 2.4) creates the router, its paths don't repeat "/services", and it has no strict option
# (trailing slashes are handled by the app-level middleware from 2a);
# every /services response is the same as before (lists, items, 404s, trailing slashes, extra segments, methods);
# requests are still logged with the full path.
# Starts its own server (port 3993, temp bookings file): your dev server and data/ are never touched.
# Usage: bash tests/test-services-router.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3993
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
SERVICE_NOT_FOUND='{"error":"Service not found"}'

echo "--- Source"

# Updated in Lesson 2.4 (homework 2b): the app is built in src/app.ts; server.ts only starts it.
if grep -sqE 'app\.(get|post|put|patch|delete)\("/services' src/app.ts; then
  fail "#1 app.ts registers no /services routes itself: found $(grep -sE 'app\.(get|post|put|patch|delete)\("/services' src/app.ts | tr -s ' ' | tr '\n' ' ')"
else
  pass "#1 app.ts registers no /services routes itself"
fi

if grep -sqE 'app\.use\(\s*"/services"\s*,' src/app.ts; then
  pass "#2 app.ts mounts a router with app.use(\"/services\", ...)"
else
  fail "#2 app.ts mounts a router with app.use(\"/services\", ...): not found"
fi

# Updated in Lesson 2.4 (homework 2e): feature folders; the router lives in src/services/services.router.ts.
ROUTER_FILE="src/services/services.router.ts"
if grep -sqE 'Router\(' $ROUTER_FILE; then
  pass "#3 $ROUTER_FILE creates a router"
else
  fail "#3 $ROUTER_FILE creates a router: no Router( found"
fi

if grep -sq '"/services' $ROUTER_FILE; then
  fail "#4 router paths don't repeat the mount path: \"/services found in $ROUTER_FILE"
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

req GET /services
check "#7 GET /services → 200 with only active services (s1, s2, s3)" \
  "$STATUS $(js "$BODY" 'b.map((s) => s.id).join(",")')" "200 s1,s2,s3"

req GET /services/s1
check "#8 GET /services/s1 → 200 with id s1" "$STATUS $(js "$BODY" 'b.id')" "200 s1"

check_404 "#9 GET /services/s4 (inactive) → handler's 404" GET /services/s4 "$SERVICE_NOT_FOUND"
check_404 "#10 GET /services/nope → handler's 404" GET /services/nope "$SERVICE_NOT_FOUND"

req GET "/services?x=1"
check "#11 GET /services?x=1 → 200 (query string ignored)" "$STATUS" "200"

echo
echo "--- Paths the router must not answer → catch-all JSON 404"

check_404 "#12 GET /services/ (trailing slash on the list)" GET /services/ "$NOT_FOUND"
check_404 "#13 GET /services/s1/ (trailing slash on an item)" GET /services/s1/ "$NOT_FOUND"
check_404 "#14 GET /services/s1/extra (extra segment)" GET /services/s1/extra "$NOT_FOUND"
check_404 "#15 GET /services//s1 (double slash)" GET /services//s1 "$NOT_FOUND"
check_404 "#16 GET /servicesX (prefix without a slash)" GET /servicesX "$NOT_FOUND"
check_404 "#17 POST /services (wrong method)" POST /services "$NOT_FOUND"
check_404 "#18 DELETE /services/s1 (wrong method)" DELETE /services/s1 "$NOT_FOUND"

echo
echo "--- Unchanged behavior"

req GET /SERVICES/s1
check "#19 GET /SERVICES/s1 → 200 (matching still ignores case, as before)" "$STATUS" "200"

req GET /health
check "#20 GET /health still → 200" "$STATUS" "200"

req GET /bookings
check "#21 GET /bookings still → 200" "$STATUS" "200"

echo
echo "--- Logger"

sleep 0.2
grep -q "GET /services/s1/extra" "$LOG" &&
  pass "#22 requests are logged with the full path (GET /services/s1/extra)" ||
  fail "#22 \"GET /services/s1/extra\" missing from the server log: the logger must log the full path"

if grep -qiE "error|failed" "$LOG"; then
  fail "#23 clean server log: found errors:"
  grep -iE "error|failed" "$LOG" | head -5
else
  pass "#23 clean server log"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
