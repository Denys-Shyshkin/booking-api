#!/usr/bin/env bash
# Lesson 2.4, homework 2g: the bookings router and the app receive the bookings service as an
# argument (createBookingsRouter(bookingsService), createApp({ bookingsService })) instead of
# importing it; server.ts passes the real one.
# Checks: the router is a factory and imports only the BookingsService type; createApp takes its
# dependencies and builds the router with them; server.ts passes the service; then a script builds
# an app with a FAKE service (no file, no rules) and every /bookings route answers from the fake:
# list, read, 404, create with Location, and a BusinessRuleError from the fake still becomes a 400.
# Uses no fixed port (the script listens on port 0) and a temp bookings file that must stay unused.
# Usage: bash tests/test-injected-service.sh   (run from any folder)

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

ROUTER="src/bookings/bookings.router.ts"
SERVICE="src/bookings/bookings.service.ts"

echo "--- Source"

if grep -sqE 'export function createBookingsRouter\(' "$ROUTER" &&
  ! grep -sqE 'export const bookingsRouter' "$ROUTER"; then
  pass "#1 $ROUTER exports createBookingsRouter (no module-level bookingsRouter)"
else
  fail "#1 $ROUTER exports createBookingsRouter (no module-level bookingsRouter)"
fi

# Every import statement from the service module must be type-only (import type { ... }).
SERVICE_IMPORTS=$(tr '\n' ' ' 2>/dev/null < "$ROUTER" | grep -oE 'import [^;]*from "\./bookings\.service\.js"')
if [[ -n "$SERVICE_IMPORTS" ]] && ! grep -qvE '^import type ' <<< "$SERVICE_IMPORTS"; then
  pass "#2 the router imports only the BookingsService type from the service module"
else
  fail "#2 the router imports only the BookingsService type from the service module: found ${SERVICE_IMPORTS:-no import}"
fi

if grep -sqE 'export type BookingsService\s*=' "$SERVICE"; then
  pass "#3 $SERVICE exports the BookingsService type"
else
  fail "#3 $SERVICE exports the BookingsService type: not found"
fi

APP=$(tr '\n' ' ' < src/app.ts)
if grep -qE 'function createApp\(\s*[^)[:space:]]' <<< "$APP" && grep -qE 'createBookingsRouter\(' <<< "$APP"; then
  pass "#4 createApp takes its dependencies and builds the bookings router with them"
else
  fail "#4 createApp takes its dependencies and builds the bookings router with them: not found in src/app.ts"
fi

if grep -qE 'createApp\(\s*[^)[:space:]]' <<< "$(tr '\n' ' ' < src/server.ts)"; then
  pass "#5 server.ts passes the dependencies to createApp"
else
  fail "#5 server.ts passes the dependencies to createApp: createApp() is called without arguments"
fi

echo
echo "--- An app with a fake bookings service"

DATA_FILE="$TMP/data/bookings.json"

cat > "$TMP/fake-service.mts" <<EOF
import { createServer } from "node:http";
import { once } from "node:events";
import { createApp } from "$PWD/src/app.ts";
import { BusinessRuleError } from "$PWD/src/shared/business-rule-error.ts";

const fakeBooking = {
  id: "fake-1",
  serviceId: "s1",
  clientName: "Fake Client",
  startTime: "2099-01-01T10:00:00.000Z",
  endTime: "2099-01-01T11:30:00.000Z",
  status: "pending" as const,
};

const bookingsService = {
  async createBooking(data: { serviceId: string; clientName: string; startTime: string }) {
    if (data.clientName === "Rejected") {
      throw new BusinessRuleError("The fake service says no");
    }
    console.log("fake createBooking called with:", data.clientName);
    return { ...fakeBooking, id: "fake-created", clientName: data.clientName };
  },
  getAllBookings() {
    return [fakeBooking];
  },
  getBookingById(bookingId: string) {
    return bookingId === fakeBooking.id ? fakeBooking : undefined;
  },
};

const server = createServer(createApp({ bookingsService }));
server.listen(0);
await once(server, "listening");

const address = server.address();
if (address === null || typeof address === "string") {
  throw new Error("Expected a TCP address");
}
const base = \`http://localhost:\${address.port}\`;

async function show(label: string, path: string, init?: RequestInit) {
  const response = await fetch(\`\${base}\${path}\`, init);
  const location = response.headers.get("location") ?? "-";
  console.log(\`\${label}:\`, response.status, location, await response.text());
}

const post = (clientName: string): RequestInit => ({
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ serviceId: "s1", clientName, startTime: "2099-02-01T10:00:00Z" }),
});

await show("list", "/bookings");
await show("read", "/bookings/fake-1");
await show("missing", "/bookings/real-id");
await show("create", "/bookings", post("Created Client"));
await show("rejected", "/bookings", post("Rejected"));

server.close();
console.log("script done");
EOF

BOOKINGS_FILE="$DATA_FILE" "$TSX" "$TMP/fake-service.mts" > "$TMP/out.log" 2>&1 &
SPID=$!
EXITED=no
for _ in $(seq 1 50); do
  if ! kill -0 "$SPID" 2>/dev/null; then
    EXITED=yes
    break
  fi
  sleep 0.1
done
[[ "$EXITED" == no ]] && kill "$SPID" 2>/dev/null
wait "$SPID" 2>/dev/null
OUT=$(cat "$TMP/out.log")

FAKE='{"id":"fake-1","serviceId":"s1","clientName":"Fake Client","startTime":"2099-01-01T10:00:00.000Z","endTime":"2099-01-01T11:30:00.000Z","status":"pending"}'

check "#6 GET /bookings → 200 with the fake's list" "$(grep '^list:' <<< "$OUT")" "list: 200 - [$FAKE]"
check "#7 GET /bookings/fake-1 → 200 with the fake's booking" "$(grep '^read:' <<< "$OUT")" "read: 200 - $FAKE"
check "#8 GET /bookings/real-id → 404 (the fake doesn't know it)" "$(grep '^missing:' <<< "$OUT")" \
  'missing: 404 - {"error":"Booking not found"}'

if grep -q '^fake createBooking called with: Created Client' <<< "$OUT"; then
  pass "#9 POST /bookings calls the fake's createBooking"
else
  fail "#9 POST /bookings calls the fake's createBooking: no call logged"
fi

CREATE_LINE=$(grep '^create:' <<< "$OUT")
if [[ "$CREATE_LINE" == 'create: 201 /bookings/fake-created {"id":"fake-created",'* ]]; then
  pass "#10 POST /bookings → 201 with the fake's booking and Location /bookings/fake-created"
else
  fail "#10 POST /bookings → 201 with the fake's booking and Location /bookings/fake-created: got $CREATE_LINE"
fi

check "#11 a BusinessRuleError from the fake → 400 with its message" "$(grep '^rejected:' <<< "$OUT")" \
  'rejected: 400 - {"error":"The fake service says no"}'

if [[ -e "$DATA_FILE" ]]; then
  fail "#12 the real storage is never touched (no bookings file created)"
else
  pass "#12 the real storage is never touched (no bookings file created)"
fi

check "#13 the script exits on its own after server.close()" "$EXITED" "yes"

CLEAN_OUT=$(grep -vE '^(missing|rejected|create|list|read):' <<< "$OUT")
if grep -qiE "error|failed" <<< "$CLEAN_OUT"; then
  fail "#14 clean output: found errors:"
  grep -iE "error|failed" <<< "$CLEAN_OUT" | head -5
else
  pass "#14 clean output"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
