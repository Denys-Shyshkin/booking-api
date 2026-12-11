#!/usr/bin/env bash
# Lesson 1.2, homework 3d: full test of the bookings API.
# Covers validation (3b), creation (3c) and reading (3d).
# Works on a server that already has bookings in memory.
# Usage: bash tests/test-bookings.sh                 (uses http://localhost:3000)
#        bash test-bookings.sh http://localhost:4000

BASE="${1:-http://localhost:3000}"
URL="$BASE/bookings"
J="Content-Type: application/json"
FUTURE="2099-01-15T10:00:00Z"
PASS=0
FAIL=0
HEADERS_FILE=$(mktemp)

# run <label> <expected status> <curl args...>
# Stores the response body in $BODY and the headers in $HEADERS_FILE.
run() {
  local label="$1" expected="$2"
  shift 2
  local out status
  out=$(curl -s -D "$HEADERS_FILE" -w $'\n%{http_code}' "$@")
  status="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  if [[ "$status" == "$expected" ]]; then
    echo "✅ $label: $status"
    PASS=$((PASS + 1))
  else
    echo "❌ $label: expected $expected, got $status"
    FAIL=$((FAIL + 1))
  fi
  echo "   $(printf '%s' "$BODY" | head -c 300)"
}

# expect_eq <label> <actual> <expected>
expect_eq() {
  if [[ "$2" == "$3" ]]; then
    echo "✅ $1"
    PASS=$((PASS + 1))
  else
    echo "❌ $1: expected '$3', got '$2'"
    FAIL=$((FAIL + 1))
  fi
}

# js <expression>: evaluates a JS expression with the parsed $BODY as `b`
js() {
  printf '%s' "$BODY" | node -e '
    let s = "";
    process.stdin.on("data", (d) => (s += d)).on("end", () => {
      let b;
      try { b = JSON.parse(s); } catch { process.stdout.write("<not json>"); return; }
      let v;
      try { v = eval(process.argv[1]); } catch { process.stdout.write("<error>"); return; }
      process.stdout.write(v === undefined ? "<missing>" : String(v));
    });' "$1"
}

field() { js "b[\"$1\"]"; }
header() { grep -i "^$1:" "$HEADERS_FILE" | head -1 | cut -d' ' -f2- | tr -d '\r'; }

echo "== Starting state"
run "GET /bookings" 200 "$URL"
expect_eq "GET /bookings returns an array" "$(js 'Array.isArray(b)')" "true"
COUNT_BEFORE=$(js 'b.length')
[[ "$COUNT_BEFORE" =~ ^[0-9]+$ ]] || COUNT_BEFORE=0
echo "   bookings already stored: $COUNT_BEFORE"

echo
echo "== Create (3c)"
run "#1 valid booking (s1, 90 min)" 201 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"  Олена  \"}" "$URL"
ID1=$(field id)
CREATED1="$BODY"
LOCATION1=$(header location)
expect_eq "#1 clientName trimmed" "$(field clientName)" "Олена"
expect_eq "#1 startTime normalized" "$(field startTime)" "2099-01-15T10:00:00.000Z"
expect_eq "#1 endTime = start + 90 min" "$(field endTime)" "2099-01-15T11:30:00.000Z"
expect_eq "#1 status is pending" "$(field status)" "pending"
expect_eq "#1 Location header" "$LOCATION1" "/bookings/$ID1"

run "#2 valid booking (s2, 30 min, short time)" 201 -H "$J" -d '{"serviceId":"s2","startTime":"2099-01-15T10:00Z","clientName":"Андрій"}' "$URL"
ID2=$(field id)
expect_eq "#2 endTime = start + 30 min" "$(field endTime)" "2099-01-15T10:30:00.000Z"
expect_eq "#2 different id from #1" "$([[ -n "$ID1" && "$ID1" != "<missing>" && "$ID1" != "$ID2" ]] && echo yes || echo no)" "yes"

run "#3 client tries to set id/status/endTime" 201 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\",\"id\":\"hacked\",\"status\":\"confirmed\",\"endTime\":\"2030-01-01T00:00:00Z\"}" "$URL"
expect_eq "#3 id set by the server" "$([[ "$(field id)" != "hacked" && "$(field id)" != "<missing>" ]] && echo yes || echo no)" "yes"
expect_eq "#3 status still pending" "$(field status)" "pending"
expect_eq "#3 endTime computed, not taken" "$(field endTime)" "2099-01-15T11:30:00.000Z"

echo
echo "== Validation (3b): shape"
run "#4 null" 400 -H "$J" -d 'null' "$URL"
run "#5 array" 400 -H "$J" -d '[1,2]' "$URL"
run "#6 missing clientName" 400 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\"}" "$URL"
run "#7 serviceId is a number" 400 -H "$J" -d "{\"serviceId\":1,\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\"}" "$URL"
run "#8 blank clientName" 400 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"   \"}" "$URL"
LONG_NAME=$(printf 'a%.0s' {1..101})
run "#9 clientName longer than 100" 400 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"$LONG_NAME\"}" "$URL"
run "#10 invalid date" 400 -H "$J" -d '{"serviceId":"s1","startTime":"tomorrow","clientName":"Олена"}' "$URL"
run "#11 date without Z" 400 -H "$J" -d '{"serviceId":"s1","startTime":"2099-01-15T10:00:00","clientName":"Олена"}' "$URL"

echo
echo "== Validation (3b): business rules"
run "#12 start in the past" 400 -H "$J" -d '{"serviceId":"s1","startTime":"2020-01-15T10:00:00Z","clientName":"Олена"}' "$URL"
run "#13 unknown service" 400 -H "$J" -d "{\"serviceId\":\"s99\",\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\"}" "$URL"
UNKNOWN_BODY="$BODY"
run "#14 inactive service" 400 -H "$J" -d "{\"serviceId\":\"s4\",\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\"}" "$URL"
expect_eq "#14 same message as unknown service" "$BODY" "$UNKNOWN_BODY"

echo
echo "== Body reading (3a)"
run "#15 broken JSON" 400 -H "$J" -d '{"serviceId":' "$URL"
run "#16 empty body" 400 -X POST -H "$J" "$URL"
run "#17 no JSON header" 415 -d '{"serviceId":"s1"}' "$URL"
expect_eq "#17 Connection: close" "$(header connection)" "close"
BIG_FILE=$(mktemp)
head -c 200000 /dev/zero | tr '\0' 'a' > "$BIG_FILE"
run "#18 body over 100 KB" 413 -H "$J" --data-binary @"$BIG_FILE" "$URL"
expect_eq "#18 Connection: close" "$(header connection)" "close"
rm -f "$BIG_FILE"

echo
echo "== Read (3d)"
run "#19 GET /bookings" 200 "$URL"
expect_eq "#19 Content-Type is JSON" "$(header content-type)" "application/json; charset=utf-8"
expect_eq "#19 exactly 3 new bookings stored (invalid ones were not)" "$(js 'b.length')" "$((COUNT_BEFORE + 3))"
expect_eq "#19 list contains booking #1" "$(js "b.some((x) => x.id === '$ID1')")" "true"
expect_eq "#19 list contains booking #2" "$(js "b.some((x) => x.id === '$ID2')")" "true"

run "#20 GET the Location from #1" 200 "$BASE$LOCATION1"
expect_eq "#20 same booking as the POST response" "$BODY" "$CREATED1"

run "#21 unknown id" 404 "$URL/00000000-0000-0000-0000-000000000000"
run "#22 trailing slash, no id" 404 "$URL/"
run "#23 extra path segment" 404 "$URL/$ID1/extra"

echo
echo "== Regression: other routes"
run "#24 GET /health" 200 "$BASE/health"
run "#25 GET /services/s1" 200 "$BASE/services/s1"
run "#26 GET /services/s4 (inactive)" 404 "$BASE/services/s4"
run "#27 unknown path" 404 "$BASE/nope"

rm -f "$HEADERS_FILE"
echo
echo "Passed: $PASS, failed: $FAIL"
