#!/usr/bin/env bash
# Lesson 1.4, homework 2c: path parameter parsing for /services/:id and /bookings/:id.
# Run before and after the refactor: every result must stay the same.
# Usage: bash tests/test-paths.sh                    (uses http://localhost:3000)
#        bash test-paths.sh http://localhost:4000

BASE="${1:-http://localhost:3000}"
PASS=0
FAIL=0

# check <label> <expected status> <path>
check() {
  local label="$1" expected="$2" path="$3" status
  status=$(curl -s -o /dev/null -w "%{http_code}" "$BASE$path")
  if [[ "$status" == "$expected" ]]; then
    echo "✅ $label: $status"
    PASS=$((PASS + 1))
  else
    echo "❌ $label: expected $expected, got $status ($path)"
    FAIL=$((FAIL + 1))
  fi
}

# One booking to read back. The start time is far in the future so this never expires.
CREATED=$(curl -s -X POST "$BASE/bookings" \
  -H "Content-Type: application/json" \
  -d '{"serviceId":"s1","clientName":"Path Test","startTime":"2099-01-01T10:00:00Z"}')
ID=$(echo "$CREATED" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')
if [[ -z "$ID" ]]; then
  echo "❌ setup: could not create a booking. Response: $CREATED"
  exit 1
fi
echo "Created booking $ID"
echo

echo "--- /services/:id"
check "#1  existing service" 200 "/services/s1"
check "#2  inactive service" 404 "/services/s4"
check "#3  unknown service" 404 "/services/nope"
check "#4  empty id" 404 "/services/"
check "#5  trailing slash" 404 "/services/s1/"
check "#6  extra segment" 404 "/services/s1/extra"
check "#7  double slash" 404 "/services//s1"
check "#8  list still works" 200 "/services"

echo
echo "--- /bookings/:id"
check "#9  existing booking" 200 "/bookings/$ID"
check "#10 unknown booking" 404 "/bookings/nope"
check "#11 empty id" 404 "/bookings/"
check "#12 trailing slash" 404 "/bookings/$ID/"
check "#13 extra segment" 404 "/bookings/$ID/extra"
check "#14 double slash" 404 "/bookings//$ID"
check "#15 list still works" 200 "/bookings"

echo
echo "--- other paths"
check "#16 prefix without slash" 404 "/servicesX"
check "#17 unknown route" 404 "/nope"

echo
echo "Passed: $PASS, failed: $FAIL"
[[ $FAIL -eq 0 ]]
