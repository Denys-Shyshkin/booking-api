#!/usr/bin/env bash
# Lesson 1.2, homework 3b: test POST /bookings validation.
# Usage: bash test-3b.sh                 (uses http://localhost:3000)
#        bash test-3b.sh http://localhost:4000

BASE="${1:-http://localhost:3000}"
URL="$BASE/bookings"
J="Content-Type: application/json"
FUTURE="2027-01-15T10:00:00Z"
PASS=0
FAIL=0

# run <label> <expected status> <curl args...>
# Prints the result and stores the response body in $BODY.
run() {
  local label="$1" expected="$2"
  shift 2
  local out status
  out=$(curl -s -w $'\n%{http_code}' "$@")
  status="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  if [[ "$status" == "$expected" ]]; then
    echo "✅ $label: $status"
    PASS=$((PASS + 1))
  else
    echo "❌ $label: expected $expected, got $status"
    FAIL=$((FAIL + 1))
  fi
  echo "   $BODY"
}

# check <label> <condition result 0/1>
check() {
  if [[ "$2" == "0" ]]; then
    echo "✅ $1"
    PASS=$((PASS + 1))
  else
    echo "❌ $1"
    FAIL=$((FAIL + 1))
  fi
}

echo "== Valid request"
run "#1 valid booking" 200 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"  Олена  \"}" "$URL"
[[ "$BODY" == *'"clientName":"Олена"'* ]]
check "#1 clientName is trimmed" $?

echo
echo "== Shape (type guard)"
run "#2 null" 400 -H "$J" -d 'null' "$URL"
run "#3 array" 400 -H "$J" -d '[1,2]' "$URL"
run "#4 missing clientName" 400 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\"}" "$URL"
run "#5 serviceId is a number" 400 -H "$J" -d "{\"serviceId\":1,\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\"}" "$URL"
run "#6 blank clientName" 400 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"   \"}" "$URL"
run "#7 invalid date" 400 -H "$J" -d '{"serviceId":"s1","startTime":"tomorrow","clientName":"Олена"}' "$URL"
run "#8 date without Z" 400 -H "$J" -d '{"serviceId":"s1","startTime":"2027-01-15T10:00:00","clientName":"Олена"}' "$URL"
LONG_NAME=$(printf 'a%.0s' {1..101})
run "#13 clientName longer than 100" 400 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"$LONG_NAME\"}" "$URL"

echo
echo "== Business rules"
run "#9 startTime in the past" 400 -H "$J" -d '{"serviceId":"s1","startTime":"2020-01-15T10:00:00Z","clientName":"Олена"}' "$URL"
run "#10 unknown service" 400 -H "$J" -d "{\"serviceId\":\"s99\",\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\"}" "$URL"
UNKNOWN_BODY="$BODY"
run "#11 inactive service" 400 -H "$J" -d "{\"serviceId\":\"s4\",\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\"}" "$URL"
[[ "$BODY" == "$UNKNOWN_BODY" ]]
check "#11 same message as #10" $?

echo
echo "== Mass assignment"
run "#12 extra status field" 200 -H "$J" -d "{\"serviceId\":\"s1\",\"startTime\":\"$FUTURE\",\"clientName\":\"Олена\",\"status\":\"confirmed\"}" "$URL"
[[ "$BODY" != *'"status"'* ]]
check "#12 status is not in the response" $?

echo
echo "== Regression from 3a"
run "#14a broken JSON" 400 -H "$J" -d '{"serviceId":"s1"' "$URL"
run "#14b no JSON header" 415 -d '{"serviceId":"s1"}' "$URL"
BIG_FILE=$(mktemp)
head -c 200000 /dev/zero | tr '\0' 'a' > "$BIG_FILE"
run "#14c body over 100 KB" 413 -H "$J" --data-binary @"$BIG_FILE" "$URL"
rm -f "$BIG_FILE"
run "#14d GET /health" 200 "$BASE/health"
run "#14e GET /services/s1" 200 "$BASE/services/s1"

echo
echo "Passed: $PASS, failed: $FAIL"
