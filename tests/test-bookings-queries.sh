#!/usr/bin/env bash
# Lesson 3.2, homework 2c: db/seed.sql adds users and bookings, and db/queries.sql gets two more
# queries: every booking with its client's and service's name, and the bookings of one day (Kyiv time).
# Checks: schema + seed run with ON_ERROR_STOP, twice; the seeded users and bookings have the given
# values; every booking lasts as long as its service; both queries return the right columns and
# rows, sorted by start time, also after a row is updated; the day starts at 00:00 Kyiv time and
# ends before 00:00 of the next day; your booking_api database holds the same data.
# Works in its own temporary database (booking_api_test_joins): booking_api is only read, never changed.
# Usage: bash tests/test-bookings-queries.sh   (run from any folder; the PostgreSQL server must be running)

cd "$(dirname "$0")/.." || exit 1

SCHEMA="db/schema.sql"
SEED="db/seed.sql"
QUERIES="db/queries.sql"
TEST_DB="booking_api_test_joins"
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

# reset: schema + seed in the test database; output in $TMP/reset.out.
reset() {
  "${PSQL[@]}" -d "$TEST_DB" -f "$SCHEMA" -f "$SEED" > "$TMP/reset.out" 2>&1
}

# booking_rows: runs db/queries.sql and prints only the booking rows (they start with a uuid),
# without the generated id: start_time|end_time|status|client_name|service_name.
booking_rows() {
  "${PSQL[@]}" -d "$TEST_DB" -f "$QUERIES" 2>&1 | grep -E '^[0-9a-f]{8}-[0-9a-f]{4}-' | cut -d '|' -f 2-
}

# show <label> <actual> <expected>: like check, but prints rows on their own lines when they differ.
show() {
  if [[ "$2" == "$3" ]]; then
    pass "$1"
  else
    fail "$1"
    echo "   expected:"; echo "$3" | sed 's/^/     /'
    echo "   got:"; echo "${2:-(no rows)}" | sed 's/^/     /'
  fi
}

finish() {
  echo
  echo "Passed: $PASS, failed: $FAIL"
  [[ $FAIL -eq 0 ]]
  exit
}

# Show every timestamptz in UTC, whatever this computer's time zone is.
export PGTZ="UTC"

ADMIN="00000000-0000-4000-8000-000000000001"
ANNA="00000000-0000-4000-8000-000000000002"
BOHDAN="00000000-0000-4000-8000-000000000003"
CLARA="00000000-0000-4000-8000-000000000004"

EXPECTED_USERS="$ADMIN|Olena Bondar|olena@example.com|admin
$ANNA|Anna Kovalenko|anna@example.com|client
$BOHDAN|Bohdan Melnyk|bohdan@example.com|client
$CLARA|Clara Shevchenko|clara@example.com|client"

# start|end|status|client|service, in UTC (Kyiv is UTC+2 on these dates)
B1="2026-12-01 13:00:00+00|2026-12-01 13:45:00+00|completed|Bohdan Melnyk|Scalp Treatment"
B2="2027-03-15 08:00:00+00|2027-03-15 09:30:00+00|confirmed|Anna Kovalenko|Haircut"
B3="2027-03-15 16:00:00+00|2027-03-15 16:30:00+00|pending|Bohdan Melnyk|Beard Trim"
B4="2027-03-16 10:00:00+00|2027-03-16 12:00:00+00|pending|Anna Kovalenko|Hair Coloring"

USERS="SELECT id, name, email, role FROM users ORDER BY id;"

# Reads the bookings table without a join, so the seed is checked separately from the queries.
SEEDED="SELECT start_time, end_time, status, client_id, service_id FROM bookings ORDER BY start_time;"
EXPECTED_SEEDED="2026-12-01 13:00:00+00|2026-12-01 13:45:00+00|completed|$BOHDAN|s4
2027-03-15 08:00:00+00|2027-03-15 09:30:00+00|confirmed|$ANNA|s1
2027-03-15 16:00:00+00|2027-03-15 16:30:00+00|pending|$BOHDAN|s2
2027-03-16 10:00:00+00|2027-03-16 12:00:00+00|pending|$ANNA|s3"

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

echo "--- Seed (times in UTC)"

if reset; then
  pass "#1 $SCHEMA then $SEED run with ON_ERROR_STOP"
else
  fail "#1 $SCHEMA then $SEED run with ON_ERROR_STOP: psql said:"
  cat "$TMP/reset.out"
  finish
fi

show "#2 the four users" "$(sql "$USERS")" "$EXPECTED_USERS"
show "#3 the four bookings" "$(sql "$SEEDED")" "$EXPECTED_SEEDED"
check "#4 every booking lasts as long as its service (bookings that don't)" \
  "$(sql "SELECT count(*) FROM bookings b JOIN services s ON s.id = b.service_id
    WHERE b.end_time <> b.start_time + s.duration_minutes * interval '1 minute';")" "0"

if reset; then
  check "#5 a second reset gives the same number of users, services and bookings" \
    "$(sql "SELECT (SELECT count(*) FROM users), (SELECT count(*) FROM services), (SELECT count(*) FROM bookings);")" "4|4|4"
else
  fail "#5 a second reset: psql said:"
  cat "$TMP/reset.out"
fi

echo
echo "--- Queries (times in UTC)"

if "${PSQL[@]}" -d "$TEST_DB" -f "$QUERIES" > "$TMP/queries.out" 2>&1; then
  pass "#6 $QUERIES runs with ON_ERROR_STOP"
else
  fail "#6 $QUERIES runs with ON_ERROR_STOP: psql said:"
  cat "$TMP/queries.out"
  finish
fi

# Without -t psql also prints the column names, one header line per query.
HEADERS=$(psql -X -q -A -v ON_ERROR_STOP=1 -d "$TEST_DB" -f "$QUERIES" 2>&1 | grep -c '^id|start_time|end_time|status|client_name|service_name$')
check "#7 both booking queries return id, start_time, end_time, status, client_name, service_name (queries that do)" \
  "$HEADERS" "2"

show "#8 all bookings by start time, then the bookings of 15 March 2027" \
  "$(booking_rows)" "$B1
$B2
$B3
$B4
$B2
$B3"

echo
echo "--- After an update"

# An update writes a new copy of the row, so it moves to the end of the table (Lesson 3.1).
sql "UPDATE bookings SET status = status WHERE service_id = 's1';" > /dev/null
show "#9 both lists are still sorted by start time" "$(booking_rows)" "$B1
$B2
$B3
$B4
$B2
$B3"

echo
echo "--- The edges of the day (Kyiv time)"

# Clara gets five bookings around the two midnights, of different lengths; only the start decides
# the day, so the 00:00 and 23:30 ones on 15 March are in, whenever they end.
sql "INSERT INTO bookings (client_id, service_id, start_time, end_time) VALUES
  ('$CLARA', 's2', '2027-03-14T23:30:00+02:00', '2027-03-15T00:00:00+02:00'),
  ('$CLARA', 's2', '2027-03-15T00:00:00+02:00', '2027-03-15T00:30:00+02:00'),
  ('$CLARA', 's2', '2027-03-15T23:30:00+02:00', '2027-03-16T00:00:00+02:00'),
  ('$CLARA', 's1', '2027-03-15T23:30:00+02:00', '2027-03-16T01:00:00+02:00'),
  ('$CLARA', 's2', '2027-03-16T00:00:00+02:00', '2027-03-16T00:15:00+02:00');" > /dev/null
# The second query's rows come after the 9 rows of the first one.
DAY=$(booking_rows | tail -n +10 | grep 'Clara' | cut -d '|' -f 1,2 | sort)
show "#10 only the three bookings that start on 15 March in Kyiv, whenever they end (start|end)" \
  "$DAY" "2027-03-14 22:00:00+00|2027-03-14 22:30:00+00
2027-03-15 21:30:00+00|2027-03-15 22:00:00+00
2027-03-15 21:30:00+00|2027-03-15 23:00:00+00"

echo
echo "--- Your database"

if "${PSQL[@]}" -d booking_api -c "SELECT 1;" > /dev/null 2>&1; then
  show "#11 booking_api holds the four users" \
    "$("${PSQL[@]}" -d booking_api -c "$USERS" 2>&1)" "$EXPECTED_USERS"
  show "#12 booking_api holds the four bookings" \
    "$("${PSQL[@]}" -d booking_api -c "$SEEDED" 2>&1)" "$EXPECTED_SEEDED"
else
  fail "#11 booking_api holds the four users: can't connect to booking_api (does it exist?)"
  fail "#12 booking_api holds the four bookings: can't connect to booking_api"
fi

finish
