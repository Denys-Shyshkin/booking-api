#!/usr/bin/env bash
# Lesson 1.3, homework 2a + 2b: loading bookings at startup, saving them on POST.
# Starts its own server for every case (port 3999, temp files only):
# your dev server and data/bookings.json are never touched.
# Usage: bash tests/test-storage.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3999
BASE="http://localhost:$PORT"
TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
TMP_NAME=$(basename "$TMP")
LOG="$TMP/server.log"
PASS=0
FAIL=0
PID=""
BARE_FILE="test-storage-$$.json"

cleanup() {
  [[ -n "$PID" ]] && kill "$PID" 2>/dev/null && wait "$PID" 2>/dev/null
  chmod -R u+rw "$TMP" 2>/dev/null
  rm -rf "$TMP"
  rm -f "$BARE_FILE"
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

# post <clientName>: POST a valid booking. Sets STATUS and BODY.
post() {
  local out
  out=$(curl -s -w $'\n%{http_code}' -H "Content-Type: application/json" \
    -d "{\"serviceId\":\"s1\",\"startTime\":\"2027-03-01T10:00:00Z\",\"clientName\":\"$1\"}" "$BASE/bookings")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
}

# check <label> <actual> <expected>
check() {
  if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: expected '$3', got '$2'"; fi
}

# file_js <file> <expression>: like js, but reads the JSON from a file
file_js() {
  if [[ -f "$1" ]]; then js "$(cat "$1")" "$2"; else printf '<no file>'; fi
}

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
echo "== Saving on POST (2b)"
DATA_DIR="$TMP/save/data"
SAVE_FILE="$DATA_DIR/bookings.json"
start_server "$SAVE_FILE"
if [[ "$STARTED" != yes ]]; then
  fail "#14-#18 server should start with a missing data folder (got: $STARTED)"
  show_log
else
  post "Олена"
  ID_A=$(js "$BODY" 'b.id')
  check "#14 first POST → 201" "$STATUS" "201"
  check "#15 the file and its folder were created, file holds 1 booking" "$(file_js "$SAVE_FILE" 'b.length')" "1"
  check "#16 the saved booking is the one returned by POST" "$(file_js "$SAVE_FILE" 'b[0] && b[0].id')" "$ID_A"

  post "Андрій"
  ID_B=$(js "$BODY" 'b.id')
  check "#17 second POST → 201, file holds 2 bookings" "$STATUS/$(file_js "$SAVE_FILE" 'b.length')" "201/2"

  curl -s -o /dev/null -H "Content-Type: application/json" -d '{"serviceId":"s99","startTime":"2027-03-01T10:00:00Z","clientName":"X"}' "$BASE/bookings"
  curl -s -o /dev/null -H "Content-Type: application/json" -d '{"serviceId":' "$BASE/bookings"
  check "#18 rejected POSTs (400) don't change the file" "$(file_js "$SAVE_FILE" 'b.length')" "2"
fi
stop_server

echo
echo "== Restart: bookings survive (2b)"
start_server "$SAVE_FILE"
if [[ "$STARTED" != yes ]]; then
  fail "#19-#21 server should start with the file it saved (got: $STARTED${EXIT_CODE:+, exit code $EXIT_CODE})"
  show_log
else
  list=$(curl -s "$BASE/bookings")
  check "#19 after restart GET /bookings has both saved bookings" \
    "$(js "$list" "b.length + ':' + b.some((x) => x.id === '$ID_A') + ':' + b.some((x) => x.id === '$ID_B')")" "2:true:true"
  check "#20 UTF-8 name survived the round trip" "$(js "$(curl -s "$BASE/bookings/$ID_A")" 'b.clientName')" "Олена"
  post "Ірина"
  check "#21 POST after restart → 201, file holds 3 bookings" "$STATUS/$(file_js "$SAVE_FILE" 'b.length')" "201/3"
fi
stop_server

echo
echo "== Write fails (2b)"
FAIL_DIR="$TMP/fail/data"
mkdir -p "$FAIL_DIR"
start_server "$FAIL_DIR/bookings.json"
if [[ "$STARTED" != yes ]]; then
  fail "#22-#26 server should start (got: $STARTED)"
  show_log
else
  post "Олена"
  check "#22 POST while the file can be written → 201" "$STATUS" "201"
  # Replace the data folder with a plain file: any write into it now fails (even as root).
  rm -rf "$FAIL_DIR"
  touch "$FAIL_DIR"
  post "Андрій"
  check "#23 POST when the write fails → 500" "$STATUS" "500"
  check "#24 the 500 body is a generic error, no internals" \
    "$(js "$BODY" "typeof b.error === 'string' && !/ENOTDIR|EEXIST|EACCES|$TMP_NAME/.test(b.error)")" "true"
  check "#25 the failed booking is not in GET /bookings (still 1)" "$(js "$(curl -s "$BASE/bookings")" 'b.length')" "1"
  check "#26 the server is still running" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/health")" "200"
fi
stop_server

echo
echo "== Bare file name, no folder part (2c)"
start_server "$BARE_FILE"
if [[ "$STARTED" != yes ]]; then
  fail "#27 server should start with BOOKINGS_FILE=$BARE_FILE (got: $STARTED)"
  show_log
else
  post "Олена"
  check "#27 BOOKINGS_FILE=$BARE_FILE: POST → 201, file created next to package.json" \
    "$STATUS/$(file_js "$BARE_FILE" 'b.length')" "201/1"
fi
stop_server

echo
echo "== 20 POSTs at the same moment (2c)"
N=20
CONC_FILE="$TMP/conc/bookings.json"
start_server "$CONC_FILE"
if [[ "$STARTED" != yes ]]; then
  fail "#28-#32 server should start (got: $STARTED)"
  show_log
else
  pids=()
  for i in $(seq 1 $N); do
    curl -s -o "$TMP/resp_$i.json" -w '%{http_code}' -H "Content-Type: application/json" \
      -d "{\"serviceId\":\"s1\",\"startTime\":\"2027-04-01T10:00:00Z\",\"clientName\":\"Client $i\"}" \
      "$BASE/bookings" > "$TMP/status_$i" &
    pids+=($!)
  done
  wait "${pids[@]}"

  ok=0
  ids=""
  for i in $(seq 1 $N); do
    [[ "$(cat "$TMP/status_$i")" == "201" ]] && ok=$((ok + 1))
    ids="$ids $(js "$(cat "$TMP/resp_$i.json")" 'b.id')"
  done
  check "#28 all $N POSTs → 201" "$ok" "$N"
  check "#29 GET /bookings has $N" "$(js "$(curl -s "$BASE/bookings")" 'b.length')" "$N"
  check "#30 the file is valid JSON and holds $N bookings" "$(file_js "$CONC_FILE" 'b.length')" "$N"
  missing=0
  for id in $ids; do
    [[ "$(file_js "$CONC_FILE" "b.some((x) => x.id === '$id')")" == "true" ]] || missing=$((missing + 1))
  done
  check "#31 every id returned by a 201 is in the file (missing)" "$missing" "0"
fi
stop_server

start_server "$CONC_FILE"
if [[ "$STARTED" != yes ]]; then
  fail "#32 after restart the server should start with the file (got: $STARTED${EXIT_CODE:+, exit code $EXIT_CODE})"
  show_log
else
  check "#32 after restart GET /bookings has all $N" "$(js "$(curl -s "$BASE/bookings")" 'b.length')" "$N"
fi
stop_server

echo
echo "== Write fails inside the save itself (2c)"
QDIR="$TMP/qfail/data"
QFILE="$QDIR/bookings.json"
mkdir -p "$QDIR"
start_server "$QFILE"
if [[ "$STARTED" != yes ]]; then
  fail "#33-#36 server should start (got: $STARTED)"
  show_log
else
  post "Олена"
  check "#33 POST while the file can be written → 201" "$STATUS" "201"
  # Put a folder where the file should be: the folder still exists, but writing the file now fails.
  rm -f "$QFILE"
  mkdir "$QFILE"
  post "Андрій"
  check "#34 POST when writing the file fails → 500" "$STATUS" "500"
  sleep 0.5
  check "#35 the server is still running" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/health")" "200"
  check "#36 the failed booking is not in GET /bookings (still 1)" "$(js "$(curl -s "$BASE/bookings")" 'b.length')" "1"
fi
stop_server

echo
echo "== Atomic write (2d)"
ADIR="$TMP/atomic/data"
AFILE="$ADIR/bookings.json"
inode() { ls -i "$1" 2>/dev/null | awk '{print $1}'; }
start_server "$AFILE"
if [[ "$STARTED" != yes ]]; then
  fail "#37-#38 server should start (got: $STARTED)"
  show_log
else
  post "Олена"
  BEFORE=$(inode "$AFILE")
  post "Андрій"
  AFTER=$(inode "$AFILE")
  if [[ -n "$BEFORE" && -n "$AFTER" && "$BEFORE" != "$AFTER" ]]; then
    pass "#37 a save replaces the file (new inode $AFTER, was $BEFORE) instead of rewriting it in place"
  else
    fail "#37 a save should replace the file, but the inode stayed '$AFTER' (was '$BEFORE'): the file was rewritten in place"
  fi
  others=$(ls -A "$ADIR" | grep -v '^bookings.json$' | tr '\n' ' ')
  check "#38 no leftover temp files next to bookings.json after successful saves" "${others:-none}" "none"
fi
stop_server

echo
echo "Passed: $PASS, failed: $FAIL"