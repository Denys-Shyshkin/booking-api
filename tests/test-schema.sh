#!/usr/bin/env bash
# Lesson 3.1, homework 2a: db/schema.sql creates the services table.
# Checks: the file exists; it runs with ON_ERROR_STOP on an empty database; the table has exactly
# the five columns with the right types, all NOT NULL, id as the primary key and active defaulting
# to true; the file inserts no rows; it can run a second time and starts from an empty table again;
# your booking_api database has the table.
# Works in its own temporary database (booking_api_test_schema): booking_api is only read, never changed.
# Usage: bash tests/test-schema.sh   (run from any folder; the PostgreSQL server must be running)

cd "$(dirname "$0")/.." || exit 1

SCHEMA="db/schema.sql"
TEST_DB="booking_api_test_schema"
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

echo "--- File"

if [[ -f "$SCHEMA" ]]; then
  pass "#1 $SCHEMA exists"
else
  fail "#1 $SCHEMA exists: not found"
  finish
fi

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $TEST_DB;" > /dev/null 2>&1
if ! "${PSQL[@]}" -d postgres -c "CREATE DATABASE $TEST_DB;" > "$TMP/create.out" 2>&1; then
  echo "Could not create the test database $TEST_DB:"
  cat "$TMP/create.out"
  exit 1
fi

echo
echo "--- First run on an empty database"

if run_schema; then
  pass "#2 $SCHEMA runs on an empty database with ON_ERROR_STOP"
else
  fail "#2 $SCHEMA runs on an empty database with ON_ERROR_STOP: psql said:"
  cat "$TMP/schema.out"
  finish
fi

check "#3 the services table exists" \
  "$(sql "SELECT to_regclass('public.services') IS NOT NULL;")" "t"

COLUMNS=$(sql "SELECT string_agg(column_name || ':' || data_type, ' ' ORDER BY column_name)
  FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'services';")
check "#4 exactly these columns and types" "$COLUMNS" \
  "active:boolean duration_minutes:integer id:text name:text price:integer"

NULLABLE=$(sql "SELECT coalesce(string_agg(column_name, ' ' ORDER BY column_name), 'none')
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'services' AND is_nullable = 'YES';")
check "#5 every column is NOT NULL (nullable columns)" "$NULLABLE" "none"

PRIMARY_KEY=$(sql "SELECT string_agg(a.attname, ' ')
  FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey)
  WHERE i.indrelid = 'public.services'::regclass AND i.indisprimary;")
check "#6 the primary key is id" "$PRIMARY_KEY" "id"

check "#7 $SCHEMA inserts no rows (that's seed.sql, 2b)" \
  "$(sql "SELECT count(*) FROM services;")" "0"

check "#8 active defaults to true (insert without active)" \
  "$(sql "INSERT INTO services (id, name, duration_minutes, price)
    VALUES ('t1', 'Test', 30, 10000) RETURNING active;")" "t"

if sql "INSERT INTO services (id, name, duration_minutes, price) VALUES ('t1', 'Again', 30, 10000);" \
  | grep -q 'duplicate key'; then
  pass "#9 a duplicate id is rejected"
else
  fail "#9 a duplicate id is rejected: the insert was not refused as a duplicate key"
fi

if sql "INSERT INTO services (id, duration_minutes, price) VALUES ('t2', 30, 10000);" \
  | grep -q 'not-null'; then
  pass "#10 a service without a name is rejected"
else
  fail "#10 a service without a name is rejected: the insert was not refused by NOT NULL"
fi

echo
echo "--- Second run"

if run_schema; then
  pass "#11 $SCHEMA runs a second time with ON_ERROR_STOP"
else
  fail "#11 $SCHEMA runs a second time with ON_ERROR_STOP: psql said:"
  cat "$TMP/schema.out"
fi

check "#12 the second run starts from an empty table (the test row from #8 is gone)" \
  "$(sql "SELECT count(*) FROM services;")" "0"

echo
echo "--- Your database"

if "${PSQL[@]}" -d booking_api -c "SELECT 1;" > /dev/null 2>&1; then
  check "#13 the booking_api database has the services table" \
    "$("${PSQL[@]}" -d booking_api -c "SELECT to_regclass('public.services') IS NOT NULL;" 2>&1)" "t"
else
  fail "#13 the booking_api database has the services table: can't connect to booking_api (does it exist?)"
fi

finish
