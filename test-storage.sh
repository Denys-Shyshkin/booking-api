#!/usr/bin/env bash
# Lesson 1.3, homework 2a: loading bookings from a JSON file at startup.
# Starts its own server for every case (port 3999, temp files only):
# your dev server and data/bookings.json are never touched.
# Usage: bash test-storage.sh   (run from the booking-api folder)

cd "$(dirname "$0")" || exit 1

PORT=3999
BASE="http://localhost:$PORT"
TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
LOG="$TMP/server.log"
PASS=0
FAIL=0
PID=""

cleanup() {
  [[ -n "$PID" ]] && kill "$PID" 2>/dev/null && wait "$PID" 2>/dev/null
  chmod -R u+rw "$TMP" 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT

if curl -s -o /dev/null "$BASE/health"; then
  echo "Something is already running on port $PORT. Stop it and run again."
  exit 1
fi

pass() { echo "✅ $1"; PASS=$((PASS + 1)); }
fail() { echo "❌ $1"; FAIL=$((FAIL + 1)); }

# start_server <bookings file>
# Starts the server with BOOKINGS_FILE=<file>. Sets STARTED=yes if it answers /health,
# or STARTED=no and EXIT_CODE=<code> if the process exits first.
start_server() {
  BOOKINGS_FILE="$1" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
  PID=$!
  STARTED=""
  EXIT_CODE=""
  for _ in $(seq 1 100); do
    if curl -s -o /dev/null "$BASE/health"; then
      STARTED=yes
      return
    fi
    if ! kill -0 "$PID" 2>/dev/null; then
      wait "$PID"
      EXIT_CODE=$?
      PID=""
      STARTED=no
      return
    fi
    sleep 0.1
  done
  STARTED=timeout
}

stop_server() {
  if [[ -n "$PID" ]]; then
    kill "$PID" 2>/dev/null
    wait "$PID" 2>/dev/null
    PID=""
  fi
}

# js <json> <expression>: evaluates a JS expression with the parsed JSON as `b`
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

show_log() { sed 's/^/   log: /' "$LOG" | head -5; }

# expect_start <label> <file> <expected number of bookings>
expect_start() {
  start_server "$2"
  if [[ "$STARTED" != yes ]]; then
    fail "$1: server should start (got: $STARTED${EXIT_CODE:+, exit code $EXIT_CODE})"
    show_log
    stop_server
    return
  fi
  local body
  body=$(curl -s "$BASE/bookings")
  local count
  count=$(js "$body" 'b.length')
  if [[ "$count" == "$3" ]]; then
    pass "$1: started, GET /bookings has $3"
  else
    fail "$1: started, but GET /bookings has '$count', expected $3"
    echo "   $(printf '%s' "$body" | head -c 300)"
  fi
  show_log
}

# expect_refuse <label> <file>
expect_refuse() {
  start_server "$2"
  if [[ "$STARTED" == no && "$EXIT_CODE" != 0 ]]; then
    pass "$1: refused to start (exit code $EXIT_CODE)"
  elif [[ "$STARTED" == no ]]; then
    fail "$1: exited, but with code 0 (should be non-zero)"
  else
    fail "$1: should refuse to start, but got: $STARTED"
  fi
  show_log
  stop_server
}

VALID_FILE="$TMP/valid.json"
cat > "$VALID_FILE" <<'JSON'
[
  {
    "id": "11111111-1111-4111-8111-111111111111",
    "serviceId": "s1",
    "clientName": "Олена",
    "startTime": "2027-01-15T10:00:00.000Z",
    "endTime": "2027-01-15T11:30:00.000Z",
    "status": "pending"
  },
  {
    "id": "22222222-2222-4222-8222-222222222222",
    "serviceId": "s2",
    "clientName": "Андрій",
    "startTime": "2027-01-16T09:00:00.000Z",
    "endTime": "2027-01-16T09:30:00.000Z",
    "status": "confirmed"
  }
]
JSON

echo "== Files the server should start with"
expect_start "#1 file does not exist" "$TMP/missing.json" 0
stop_server
expect_start "#2 folder does not exist" "$TMP/no-such-folder/bookings.json" 0
stop_server
printf '[]' > "$TMP/empty-array.json"
expect_start "#3 empty array []" "$TMP/empty-array.json" 0
stop_server

echo
echo "== Valid file with 2 bookings"
expect_start "#4 valid file" "$VALID_FILE" 2
if [[ "$STARTED" == yes ]]; then
  body=$(curl -s "$BASE/bookings/11111111-1111-4111-8111-111111111111")
  name=$(js "$body" 'b.clientName')
  [[ "$name" == "Олена" ]] && pass "#5 GET /bookings/:id finds a loaded booking (UTF-8 name intact)" \
    || fail "#5 GET /bookings/:id: expected clientName 'Олена', got '$name'"

  body=$(curl -s -H "Content-Type: application/json" \
    -d '{"serviceId":"s2","startTime":"2027-02-01T10:00:00Z","clientName":"Ірина"}' "$BASE/bookings")
  [[ "$(js "$body" 'b.status')" == "pending" ]] && pass "#6 POST still works after loading" \
    || fail "#6 POST after loading failed: $(printf '%s' "$body" | head -c 200)"

  count=$(js "$(curl -s "$BASE/bookings")" 'b.length')
  [[ "$count" == "3" ]] && pass "#7 new booking added to the loaded ones (3 total)" \
    || fail "#7 expected 3 bookings after POST, got '$count'"
fi
stop_server

echo
echo "== Files the server must refuse to start with"
printf '[{"id":' > "$TMP/broken.json"
expect_refuse "#8 broken JSON" "$TMP/broken.json"
: > "$TMP/empty.json"
expect_refuse "#9 empty file (0 bytes)" "$TMP/empty.json"
printf '{}' > "$TMP/object.json"
expect_refuse "#10 object instead of array" "$TMP/object.json"
printf '[{"id":"x"}]' > "$TMP/bad-item.json"
expect_refuse "#11 array with an incomplete booking" "$TMP/bad-item.json"
sed 's/"confirmed"/"maybe"/' "$VALID_FILE" > "$TMP/bad-status.json"
expect_refuse "#12 booking with an unknown status" "$TMP/bad-status.json"

cp "$VALID_FILE" "$TMP/locked.json"
chmod 000 "$TMP/locked.json"
if [[ -r "$TMP/locked.json" ]]; then
  echo "⏭️  #13 unreadable file: skipped (running as root, chmod can't block reading)"
else
  expect_refuse "#13 unreadable file (EACCES)" "$TMP/locked.json"
fi

echo
echo "Passed: $PASS, failed: $FAIL"