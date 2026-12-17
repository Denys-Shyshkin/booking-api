#!/usr/bin/env bash
# Lesson 2.4, homework 2b: createApp() in src/app.ts; server.ts only loads, listens and shuts down.
# Checks: app.ts exports createApp and doesn't listen, create a server or load bookings; server.ts
# doesn't build the app itself and calls createApp(); then small scripts import app.ts in their own
# process (like a test would): importing it starts nothing and the process exits by itself; each
# createApp() call returns a new app; an app started on port 0 answers /health, the catch-all 404
# and POST /bookings, and the process exits after server.close().
# Uses no fixed port (the scripts listen on port 0) and a temp bookings file: data/ is never touched.
# Usage: bash tests/test-app.sh   (run from any folder)

cd "$(dirname "$0")/.." || exit 1

TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
PASS=0
FAIL=0

cleanup() {
  rm -rf "$TMP"
}
trap cleanup EXIT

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

# run_script <file>: runs it with tsx and waits up to 5 s for the process to exit on its own.
# Sets OUT (stdout + stderr) and EXITED (yes / no). A process still running after 5 s is killed.
run_script() {
  BOOKINGS_FILE="$TMP/bookings.json" "$TSX" "$1" > "$TMP/script.log" 2>&1 &
  local pid=$!
  EXITED=no
  for _ in $(seq 1 50); do
    if ! kill -0 "$pid" 2>/dev/null; then
      EXITED=yes
      break
    fi
    sleep 0.1
  done
  if [[ "$EXITED" == no ]]; then
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
  fi
  OUT=$(cat "$TMP/script.log")
}

APP_FILE="$PWD/src/app.ts"
# Updated in Lesson 2.4 (homework 2g, 2h): createApp() takes the bookings service; the scripts build
# it the way server.ts does (a repository on a temp file, then the service on top).
REPO_FILE="$PWD/src/bookings/bookings.repository.ts"
SERVICE_FILE="$PWD/src/bookings/bookings.service.ts"

echo "--- Source"

if grep -qE 'export (async )?function createApp\(|export const createApp\s*=' src/app.ts 2>/dev/null; then
  pass "#1 src/app.ts exports createApp"
else
  fail "#1 src/app.ts exports createApp: not found"
fi

if [[ -e src/app.ts ]] && ! grep -qE '\.listen\(|createServer|loadBookings' src/app.ts; then
  pass "#2 app.ts doesn't listen, create a server or load bookings"
else
  fail "#2 app.ts doesn't listen, create a server or load bookings: src/app.ts is missing, or found $(grep -snE '\.listen\(|createServer|loadBookings' src/app.ts | tr -s ' ' | tr '\n' ' ')"
fi

if grep -qE 'express\(\)|app\.(use|get|post|disable)\(' src/server.ts; then
  fail "#3 server.ts doesn't build the app itself: found $(grep -nE 'express\(\)|app\.(use|get|post|disable)\(' src/server.ts | tr -s ' ' | tr '\n' ' ')"
else
  pass "#3 server.ts doesn't build the app itself"
fi

if grep -qE 'createApp\(' src/server.ts; then
  pass "#4 server.ts calls createApp()"
else
  fail "#4 server.ts calls createApp(): not found"
fi

echo
echo "--- Importing app.ts starts nothing"

cat > "$TMP/import-only.mts" <<EOF
import { createApp } from "$APP_FILE";
import { createBookingsRepository } from "$REPO_FILE";
import { createBookingsService } from "$SERVICE_FILE";

const bookingsService = createBookingsService(
  createBookingsRepository("$TMP/bookings.json"),
);

const first = createApp({ bookingsService });
const second = createApp({ bookingsService });
console.log("type:", typeof first);
console.log("new app per call:", first !== second);
console.log("script done");
EOF

run_script "$TMP/import-only.mts"
check "#5 a script that imports app.ts and calls createApp() exits on its own" "$EXITED" "yes"

if grep -q "script done" <<< "$OUT"; then
  pass "#6 the script runs to the end"
else
  fail "#6 the script runs to the end: output was: $OUT"
fi

if grep -qiE "listening|bookings were loaded|no bookings yet" <<< "$OUT"; then
  fail "#7 importing app.ts doesn't listen or load bookings: found $(grep -iE 'listening|bookings were loaded|no bookings yet' <<< "$OUT" | tr '\n' ' ')"
else
  pass "#7 importing app.ts doesn't listen or load bookings"
fi

check "#8 createApp() returns a function (an Express app)" "$(grep '^type:' <<< "$OUT")" "type: function"
check "#9 each createApp() call returns a new app" "$(grep '^new app per call:' <<< "$OUT")" "new app per call: true"

echo
echo "--- An app on port 0, like a test would start it"

cat > "$TMP/port-zero.mts" <<EOF
import { createServer } from "node:http";
import { once } from "node:events";
import { createApp } from "$APP_FILE";
import { createBookingsRepository } from "$REPO_FILE";
import { createBookingsService } from "$SERVICE_FILE";

const bookingsService = createBookingsService(
  createBookingsRepository("$TMP/bookings.json"),
);

const server = createServer(createApp({ bookingsService }));
server.listen(0);
await once(server, "listening");

const address = server.address();
if (address === null || typeof address === "string") {
  throw new Error("Expected a TCP address");
}
const base = \`http://localhost:\${address.port}\`;

const health = await fetch(\`\${base}/health\`);
console.log("health:", health.status);

const unknown = await fetch(\`\${base}/unknown\`);
console.log("unknown:", unknown.status, await unknown.text());

const created = await fetch(\`\${base}/bookings\`, {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({
    serviceId: "s1",
    clientName: "App Test",
    startTime: "2099-08-01T10:00:00Z",
  }),
});
console.log("post:", created.status);

server.close();
console.log("script done");
EOF

run_script "$TMP/port-zero.mts"
check "#10 GET /health → 200" "$(grep '^health:' <<< "$OUT")" "health: 200"
check "#11 GET /unknown → JSON 404" "$(grep '^unknown:' <<< "$OUT")" 'unknown: 404 {"error":"Not found"}'
check "#12 POST /bookings → 201" "$(grep '^post:' <<< "$OUT")" "post: 201"
check "#13 the process exits on its own after server.close()" "$EXITED" "yes"

if grep -qE "^(GET|POST) " <<< "$OUT"; then
  pass "#14 the request logger runs in an app from createApp()"
else
  fail "#14 the request logger runs in an app from createApp(): no request lines in the output"
fi

# The 404 body line contains the word "error" by design, so it is left out here.
CLEAN_OUT=$(grep -v '^unknown:' <<< "$OUT")
if grep -qiE "error|failed" <<< "$CLEAN_OUT"; then
  fail "#15 clean output: found errors:"
  grep -iE "error|failed" <<< "$CLEAN_OUT" | head -5
else
  pass "#15 clean output"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
