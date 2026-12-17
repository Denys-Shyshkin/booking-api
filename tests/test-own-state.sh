#!/usr/bin/env bash
# Lesson 2.4, homework 2h: the bookings repository and service are factories with their own state;
# server.ts (the composition root) builds them and passes them in.
# Checks: the repository exports createBookingsRepository(file) and keeps no bookings, queue or file
# path at module level; it doesn't import the config; the service exports createBookingsService and
# no module-level booking functions; server.ts builds the repository from config.bookingsFile, loads
# it, builds the service and passes it to createApp. Then a script builds two apps in one process,
# each on its own temp file (like two tests would): a booking created in app A is not in app B,
# each file holds only its own bookings, and a third repository on A's file loads A's booking.
# Uses no fixed port (the script listens on port 0) and temp files only.
# Usage: bash tests/test-own-state.sh   (run from any folder)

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

REPO="src/bookings/bookings.repository.ts"
SERVICE="src/bookings/bookings.service.ts"

echo "--- Source"

if grep -sqE 'export function createBookingsRepository\(' "$REPO"; then
  pass "#1 $REPO exports createBookingsRepository"
else
  fail "#1 $REPO exports createBookingsRepository: not found"
fi

# Module level = a line that starts without indentation.
MODULE_STATE=$(grep -snE '^(let|const|var) ' "$REPO" | tr -s ' ' | tr '\n' ' ')
if [[ -z "$MODULE_STATE" && -e "$REPO" ]]; then
  pass "#2 the repository has no module-level variables (bookings, queue, file paths live in the factory)"
else
  fail "#2 the repository has no module-level variables: found $MODULE_STATE"
fi

if grep -sqE 'config\.js"' "$REPO"; then
  fail "#3 the repository doesn't import the config (it gets the file path as an argument)"
else
  pass "#3 the repository doesn't import the config (it gets the file path as an argument)"
fi

if grep -sqE 'export function createBookingsService\(' "$SERVICE" &&
  ! grep -sqE '^export (async )?function (createBooking|getAllBookings|getBookingById)\(' "$SERVICE"; then
  pass "#4 $SERVICE exports createBookingsService and no module-level booking functions"
else
  fail "#4 $SERVICE exports createBookingsService and no module-level booking functions"
fi

SERVER=$(tr '\n' ' ' < src/server.ts)
if grep -qE 'createBookingsRepository\(\s*config\.bookingsFile\s*\)' <<< "$SERVER" &&
  grep -qE '\.loadBookings\(\)' <<< "$SERVER" &&
  grep -qE 'createBookingsService\(' <<< "$SERVER" &&
  ! grep -qE 'import \* as' <<< "$SERVER"; then
  pass "#5 server.ts builds the repository from config.bookingsFile, loads it and builds the service"
else
  fail "#5 server.ts builds the repository from config.bookingsFile, loads it and builds the service (no namespace import left)"
fi

echo
echo "--- Two apps in one process, each with its own store"

FILE_A="$TMP/a/bookings.json"
FILE_B="$TMP/b/bookings.json"

cat > "$TMP/two-apps.mts" <<EOF
import { createServer } from "node:http";
import { once } from "node:events";
import { createApp } from "$PWD/src/app.ts";
import { createBookingsRepository } from "$PWD/$REPO";
import { createBookingsService } from "$PWD/$SERVICE";

function buildApp(file: string) {
  const repository = createBookingsRepository(file);
  return createApp({ bookingsService: createBookingsService(repository) });
}

async function call(app: ReturnType<typeof buildApp>, method: string, path: string, body?: unknown) {
  const server = createServer(app);
  server.listen(0);
  await once(server, "listening");
  const address = server.address();
  if (address === null || typeof address === "string") {
    throw new Error("Expected a TCP address");
  }
  const response = await fetch(\`http://localhost:\${address.port}\${path}\`, {
    method,
    headers: { "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await response.text();
  server.close();
  return { status: response.status, json: JSON.parse(text) };
}

const appA = buildApp("$FILE_A");
const appB = buildApp("$FILE_B");

const created = await call(appA, "POST", "/bookings", {
  serviceId: "s1",
  clientName: "Only In A",
  startTime: "2099-06-01T10:00:00Z",
});
console.log("create in A:", created.status);

const listA = await call(appA, "GET", "/bookings");
const listB = await call(appB, "GET", "/bookings");
console.log("A has:", listA.json.length);
console.log("B has:", listB.json.length);

const readInB = await call(appB, "GET", \`/bookings/\${created.json.id}\`);
console.log("A's booking in B:", readInB.status);

const createdB = await call(appB, "POST", "/bookings", {
  serviceId: "s2",
  clientName: "Only In B",
  startTime: "2099-06-02T10:00:00Z",
});
console.log("create in B:", createdB.status);

const reloaded = createBookingsRepository("$FILE_A");
await reloaded.loadBookings();
console.log(
  "reloaded from A's file:",
  reloaded.findAllBookings().map((b) => b.clientName).join(","),
);

console.log("script done");
EOF

"$TSX" "$TMP/two-apps.mts" > "$TMP/out.log" 2>&1 &
SPID=$!
EXITED=no
for _ in $(seq 1 80); do
  if ! kill -0 "$SPID" 2>/dev/null; then
    EXITED=yes
    break
  fi
  sleep 0.1
done
[[ "$EXITED" == no ]] && kill "$SPID" 2>/dev/null
wait "$SPID" 2>/dev/null
OUT=$(cat "$TMP/out.log")

check "#6 POST /bookings in app A → 201" "$(grep '^create in A:' <<< "$OUT")" "create in A: 201"
check "#7 app A lists its booking" "$(grep '^A has:' <<< "$OUT")" "A has: 1"
check "#8 app B (its own store) lists nothing" "$(grep '^B has:' <<< "$OUT")" "B has: 0"
check "#9 A's booking id is a 404 in app B" "$(grep "^A's booking in B:" <<< "$OUT")" "A's booking in B: 404"
check "#10 POST /bookings in app B → 201" "$(grep '^create in B:' <<< "$OUT")" "create in B: 201"

NAMES_A=$(node -e 'try{console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).map(b=>b.clientName).join(","))}catch{console.log("<no file>")}' "$FILE_A")
NAMES_B=$(node -e 'try{console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).map(b=>b.clientName).join(","))}catch{console.log("<no file>")}' "$FILE_B")
check "#11 A's file holds only A's booking" "$NAMES_A" "Only In A"
check "#12 B's file holds only B's booking" "$NAMES_B" "Only In B"

check "#13 a new repository on A's file loads A's booking" \
  "$(grep '^reloaded from' <<< "$OUT")" "reloaded from A's file: Only In A"

check "#14 the script exits on its own" "$EXITED" "yes"

if grep -qiE "error|failed" <<< "$OUT"; then
  fail "#15 clean output: found errors:"
  grep -iE "error|failed" <<< "$OUT" | head -5
else
  pass "#15 clean output"
fi

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
