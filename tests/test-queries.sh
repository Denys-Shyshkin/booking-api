#!/usr/bin/env bash
# Lesson 3.1, homework 2c: db/queries.sql holds the two queries behind GET /services and
# GET /services/:id (with the id fixed to 's1' until Lesson 3.3 brings parameters).
# Checks: the file exists; it runs with ON_ERROR_STOP after schema + seed; the output is the active
# services in id order, then service s1; the list keeps its order after a row is updated; an
# inactive service is left out of both queries; the file only reads (no rows change).
# Works in its own temporary database (booking_api_test_queries): booking_api is never touched.
# Usage: bash tests/test-queries.sh   (run from any folder; the PostgreSQL server must be running)

cd "$(dirname "$0")/.." || exit 1

SCHEMA="db/schema.sql"
SEED="db/seed.sql"
QUERIES="db/queries.sql"
TEST_DB="booking_api_test_queries"
TMP=$(mktemp -d)
PASS=0
FAIL=0

# -X: ignore ~/.psqlrc, so your own psql settings can't change the output
# -q: no replies like UPDATE 1; -A -t: plain values only, columns separated by |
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

# reset: schema + seed in the test database.
reset() {
  "${PSQL[@]}" -d "$TEST_DB" -f "$SCHEMA" -f "$SEED" > "$TMP/reset.out" 2>&1
}

# run_queries: runs db/queries.sql and prints the service rows (they start with s1, s2, ...) on one
# line, separated by spaces. The booking queries are checked by test-bookings-queries.sh.
run_queries() {
  "${PSQL[@]}" -d "$TEST_DB" -f "$QUERIES" 2>&1 | grep -E '^s[0-9]+\|' | tr '\n' ' '
}

# all_rows: every row of the table, in id order, on one line.
all_rows() {
  sql "SELECT id, name, duration_minutes, price, active FROM services ORDER BY id;" | tr '\n' ' '
}

finish() {
  echo
  echo "Passed: $PASS, failed: $FAIL"
  [[ $FAIL -eq 0 ]]
  exit
}

S1="s1|Haircut|90|150000|t"
S2="s2|Beard Trim|30|75000|t"
S3="s3|Hair Coloring|120|350000|t"

if ! pg_isready -q; then
  echo "PostgreSQL is not accepting connections. Start it (brew services start postgresql@18) and run again."
  exit 1
fi

echo "--- File"

if [[ -f "$QUERIES" ]]; then
  pass "#1 $QUERIES exists"
else
  fail "#1 $QUERIES exists: not found"
  finish
fi

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $TEST_DB;" > /dev/null 2>&1
if ! "${PSQL[@]}" -d postgres -c "CREATE DATABASE $TEST_DB;" > "$TMP/create.out" 2>&1 || ! reset; then
  echo "Could not set up the test database $TEST_DB with $SCHEMA and $SEED:"
  cat "$TMP/create.out" "$TMP/reset.out" 2> /dev/null
  exit 1
fi

echo
echo "--- The seeded services"

SEEDED=$(all_rows)

if "${PSQL[@]}" -d "$TEST_DB" -f "$QUERIES" > "$TMP/queries.out" 2>&1; then
  pass "#2 $QUERIES runs with ON_ERROR_STOP"
else
  fail "#2 $QUERIES runs with ON_ERROR_STOP: psql said:"
  cat "$TMP/queries.out"
  finish
fi

check "#3 output: active services in id order (s1, s2, s3), then service s1" \
  "$(run_queries)" "$S1 $S2 $S3 $S1 "

check "#4 $QUERIES only reads: no row changed" "$(all_rows)" "$SEEDED"

echo
echo "--- After an update"

# Lab 3, Part 2: an update writes a new copy of the row, so s1 moves to the end of the table.
sql "UPDATE services SET name = name WHERE id = 's1';" > /dev/null
check "#5 the list is still in id order after s1 is updated" \
  "$(run_queries)" "$S1 $S2 $S3 $S1 "

echo
echo "--- With s1 inactive"

sql "UPDATE services SET active = false WHERE id = 's1';" > /dev/null
check "#6 inactive s1 is left out of the list and isn't found by id (output: s2, s3 only)" \
  "$(run_queries)" "$S2 $S3 "

finish
