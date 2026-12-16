#!/usr/bin/env bash
# Lesson 2.1, homework 2b: Express error middleware replaces the safety net.
# Checks: the router's promise goes to Express (no .catch in the app files), a 4-parameter error
# middleware exists (server.ts, app.ts or src/middleware/ since Lesson 2.4), and an unexpected
# error (a failed file write) ends as the same JSON 500 as before.
# Starts its own server (port 3997, temp files only): your dev server and data/ are never touched.
# Usage: bash tests/test-errors.sh   (run from the booking-api folder)

cd "$(dirname "$0")/.." || exit 1

PORT=3997
BASE="http://localhost:$PORT"
TSX="./node_modules/.bin/tsx"
TMP=$(mktemp -d)
TMP_NAME=$(basename "$TMP")
LOG="$TMP/server.log"
DATA_DIR="$TMP/data"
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

# post <client name>: POST /bookings, sets STATUS, CTYPE and BODY.
post() {
  local out
  out=$(curl -s -D "$TMP/headers" -w $'\n%{http_code}' -X POST "$BASE/bookings" \
    -H "Content-Type: application/json" \
    -d "{\"serviceId\":\"s1\",\"clientName\":\"$1\",\"startTime\":\"2099-01-01T10:00:00Z\"}")
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  CTYPE=$(grep -i '^content-type:' "$TMP/headers" | cut -d' ' -f2- | tr -d '\r')
}

echo "--- App source"

# Updated in Lesson 2.4 (homework 2a): the error middleware lives in src/middleware/, and the app
# may be built outside server.ts (app.ts), so these checks read the app files and the middleware.
# The storage's promise queue (.catch on its own chain) is not app code and isn't read here.
APP_FILES=$(ls src/server.ts src/app.ts src/middleware/*.ts 2>/dev/null)
# Joined into one line, so a signature that Prettier split over several lines still matches.
SOURCE=$(cat $APP_FILES | tr '\n' ' ')

if [[ "$SOURCE" == *".catch("* ]]; then
  fail "#1 no .catch( in the app or middleware: the router's promise should go to Express"
else
  pass "#1 no .catch( in the app or middleware: the router's promise goes to Express"
fi

if echo "$SOURCE" | grep -Eq '\(\s*_?err[a-zA-Z]*\s*(:[^,]*)?,\s*_?req[a-zA-Z]*\s*(:[^,]*)?,\s*_?res[a-zA-Z]*\s*(:[^,]*)?,\s*_?next'; then
  pass "#2 an error middleware with 4 parameters (err, req, res, next) exists"
else
  fail "#2 an error middleware with 4 parameters (err, req, res, next) exists: not found"
fi

echo
echo "--- An unexpected error: the bookings file can't be written"

mkdir -p "$DATA_DIR"
BOOKINGS_FILE="$DATA_DIR/bookings.json" PORT=$PORT "$TSX" src/server.ts > "$LOG" 2>&1 &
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
  fail "#3 server starts"
  echo "Server log:"
  cat "$LOG"
  echo
  echo "Passed: $PASS, failed: $FAIL"
  exit 1
fi

post "Before"
check "#3 POST while the file can be written → 201" "$STATUS" "201"

# Replace the data folder with a plain file: any write into it now fails.
rm -rf "$DATA_DIR"
touch "$DATA_DIR"

post "After"
check "#4 POST when the write fails → 500" "$STATUS" "500"
check "#5 Content-Type is JSON" "$CTYPE" "application/json; charset=utf-8"
check "#6 body is exactly the generic error" "$BODY" '{"error":"Something went wrong"}'

if [[ "$BODY" == *"<"* || "$BODY" == *"$TMP_NAME"* || "$BODY" == *"node_modules"* ]]; then
  fail "#7 body has no HTML, paths or stack"
else
  pass "#7 body has no HTML, paths or stack"
fi

sleep 0.3
grep -q "Failed request:" "$LOG" &&
  pass "#8 the error is logged with \"Failed request:\"" ||
  fail "#8 \"Failed request:\" missing from the server log"

grep -Eq "ENOTDIR|EEXIST" "$LOG" &&
  pass "#9 the log has the real error (ENOTDIR/EEXIST)" ||
  fail "#9 the real error (ENOTDIR/EEXIST) missing from the server log"

check "#10 the server is still running" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/health")" "200"

NOTFOUND=$(curl -s "$BASE/nope")
check "#11 unknown route still gets the JSON 404" "$NOTFOUND" '{"error":"Not found"}'

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
