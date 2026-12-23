#!/usr/bin/env bash
# Lesson 3.2, homework 2b: db/schema.sql creates the bookings table.
# Checks: the file runs with ON_ERROR_STOP on an empty database; the table has exactly the seven
# columns with the right types, all NOT NULL, id as the primary key; id, status and created_at are
# filled in by the database; bookings with an unknown client or service, an end that isn't after
# the start, or an unknown status are rejected; a client or service with bookings can't be deleted,
# one without bookings can; client_id and service_id have an index; the file can run a second time
# while bookings exist; your booking_api database has the table and still holds the four services.
# Works in its own temporary database (booking_api_test_bookings): booking_api is only read, never changed.
# Usage: bash tests/test-bookings-table.sh   (run from any folder; the PostgreSQL server must be running)

cd "$(dirname "$0")/.." || exit 1

SCHEMA="db/schema.sql"
TEST_DB="booking_api_test_bookings"
TMP=$(mktemp -d)
PASS=0
FAIL=0

# -X: ignore ~/.psqlrc, so your own psql settings can't change the output
# -q: no replies like CREATE TABLE; -A -t: plain values only (no table borders, no headers)
PSQL=(psql -X -q -A -t -v ON_ERROR_STOP=1)

cleanup() {
  "${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $TEST_DB;" > /dev/null 2>&1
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

# sql <statement>: runs one statement in the test database and prints the result.
sql() {
  "${PSQL[@]}" -d "$TEST_DB" -c "$1" 2>&1
}

# run_schema: runs db/schema.sql in the test database; output in $TMP/schema.out.
run_schema() {
  "${PSQL[@]}" -d "$TEST_DB" -f "$SCHEMA" > "$TMP/schema.out" 2>&1
}

# rejected <label> <statement> <text>: the statement must fail with an error containing <text>.
rejected() {
  local out
  out=$(sql "$2")
  if [[ "$out" == *"$3"* ]]; then
    pass "$1"
  else
    fail "$1: expected an error with '$3', got: ${out:-no error, the statement succeeded}"
  fi
}

finish() {
  echo
  echo "Passed: $PASS, failed: $FAIL"
  [[ $FAIL -eq 0 ]]
  exit
}

if ! pg_isready -q; then
  echo "PostgreSQL is not accepting connections. Start it (brew services start postgresql@18) and run again."
  exit 1
fi

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $TEST_DB;" > /dev/null 2>&1
if ! "${PSQL[@]}" -d postgres -c "CREATE DATABASE $TEST_DB;" > "$TMP/create.out" 2>&1; then
  echo "Could not create the test database $TEST_DB:"
  cat "$TMP/create.out"
  exit 1
fi

echo "--- Structure"

if run_schema; then
  pass "#1 $SCHEMA runs on an empty database with ON_ERROR_STOP"
else
  fail "#1 $SCHEMA runs on an empty database with ON_ERROR_STOP: psql said:"
  cat "$TMP/schema.out"
  finish
fi

if [[ "$(sql "SELECT to_regclass('public.bookings') IS NOT NULL;")" == "t" ]]; then
  pass "#2 the bookings table exists"
else
  fail "#2 the bookings table exists: not found"
  finish
fi

COLUMNS=$(sql "SELECT string_agg(column_name || ':' || data_type, ', ' ORDER BY column_name)
  FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'bookings';")
check "#3 exactly these columns and types" "$COLUMNS" \
  "client_id:uuid, created_at:timestamp with time zone, end_time:timestamp with time zone, id:uuid, service_id:text, start_time:timestamp with time zone, status:text"

NULLABLE=$(sql "SELECT coalesce(string_agg(column_name, ' ' ORDER BY column_name), 'none')
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'bookings' AND is_nullable = 'YES';")
check "#4 every column is NOT NULL (nullable columns)" "$NULLABLE" "none"

PRIMARY_KEY=$(sql "SELECT string_agg(a.attname, ' ')
  FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey)
  WHERE i.indrelid = 'public.bookings'::regclass AND i.indisprimary;")
check "#5 the primary key is id" "$PRIMARY_KEY" "id"

# Two clients and two services: the first of each gets bookings, the second stays without.
CLIENT="11111111-1111-4111-8111-111111111111"
FREE_CLIENT="22222222-2222-4222-8222-222222222222"
NO_CLIENT="99999999-9999-4999-8999-999999999999"
SETUP=$(sql "INSERT INTO users (id, name, email) VALUES
    ('$CLIENT', 'Test One', 'one@example.com'), ('$FREE_CLIENT', 'Test Two', 'two@example.com');
  INSERT INTO services (id, name, duration_minutes, price) VALUES
    ('t1', 'Test', 60, 10000), ('t2', 'Free', 30, 5000);")
if [[ -n "$SETUP" ]]; then
  echo "Could not add the test users and services:"
  echo "$SETUP"
  exit 1
fi

START="2099-01-15T10:00:00Z"
END="2099-01-15T11:00:00Z"
INSERT="INSERT INTO bookings (client_id, service_id, start_time, end_time)"

echo
echo "--- Accepted bookings"

check "#6 a booking gets an id, the status pending and the current time" \
  "$(sql "$INSERT VALUES ('$CLIENT', 't1', '$START', '$END')
    RETURNING id IS NOT NULL, status, created_at = now();")" "t|pending|t"

check "#7 the same client can have a second booking" \
  "$(sql "$INSERT VALUES ('$CLIENT', 't1', '2099-01-16T10:00:00Z', '2099-01-16T11:00:00Z');
    SELECT count(*) FROM bookings;")" "2"

for STATUS in confirmed cancelled completed; do
  OUT=$(sql "UPDATE bookings SET status = '$STATUS';")
  [[ -n "$OUT" ]] && break
done
if [[ -z "$OUT" ]]; then
  pass "#8 the statuses confirmed, cancelled and completed are accepted"
else
  fail "#8 the statuses confirmed, cancelled and completed are accepted: $STATUS gave: $OUT"
fi

echo
echo "--- Rejected bookings"

rejected "#9 an unknown client" \
  "$INSERT VALUES ('$NO_CLIENT', 't1', '$START', '$END');" "foreign key"
rejected "#10 an unknown service" \
  "$INSERT VALUES ('$CLIENT', 'nope', '$START', '$END');" "foreign key"
rejected "#11 an end before the start" \
  "$INSERT VALUES ('$CLIENT', 't1', '$END', '$START');" "check constraint"
rejected "#12 an end equal to the start" \
  "$INSERT VALUES ('$CLIENT', 't1', '$START', '$START');" "check constraint"
rejected "#13 an unknown status" \
  "INSERT INTO bookings (client_id, service_id, start_time, end_time, status)
    VALUES ('$CLIENT', 't1', '$START', '$END', 'canceled');" "check constraint"

echo
echo "--- Deleting clients and services"

rejected "#14 a client with bookings can't be deleted" \
  "DELETE FROM users WHERE id = '$CLIENT';" "foreign key"
rejected "#15 a service with bookings can't be deleted" \
  "DELETE FROM services WHERE id = 't1';" "foreign key"
check "#16 a client and a service without bookings can be deleted" \
  "$(sql "DELETE FROM users WHERE id = '$FREE_CLIENT'; DELETE FROM services WHERE id = 't2';
    SELECT (SELECT count(*) FROM users), (SELECT count(*) FROM services);")" "1|1"

echo
echo "--- Indexes"

# has_index <column>: is there an index on bookings whose first column is this one?
has_index() {
  sql "SELECT count(*) > 0 FROM pg_index i
    JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[0]
    WHERE i.indrelid = 'public.bookings'::regclass AND a.attname = '$1';"
}
check "#17 client_id has an index" "$(has_index client_id)" "t"
check "#18 service_id has an index" "$(has_index service_id)" "t"

echo
echo "--- Second run"

if run_schema; then
  check "#19 $SCHEMA runs again while bookings exist and starts from empty tables" \
    "$(sql "SELECT (SELECT count(*) FROM bookings), (SELECT count(*) FROM users), (SELECT count(*) FROM services);")" "0|0|0"
else
  fail "#19 $SCHEMA runs again while bookings exist: psql said:"
  cat "$TMP/schema.out"
fi

echo
echo "--- Your database"

if "${PSQL[@]}" -d booking_api -c "SELECT 1;" > /dev/null 2>&1; then
  check "#20 booking_api has the bookings table" \
    "$("${PSQL[@]}" -d booking_api -c "SELECT to_regclass('public.bookings') IS NOT NULL;" 2>&1)" "t"
  check "#21 booking_api still holds the four services" \
    "$("${PSQL[@]}" -d booking_api -c "SELECT count(*) FROM services;" 2>&1)" "4"
else
  fail "#20 booking_api has the bookings table: can't connect to booking_api (does it exist?)"
  fail "#21 booking_api still holds the four services: can't connect to booking_api"
fi

finish
