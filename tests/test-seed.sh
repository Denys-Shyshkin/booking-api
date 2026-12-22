#!/usr/bin/env bash
# Lesson 3.1, homework 2b: db/seed.sql inserts the four services the app has today.
# Checks: the file exists; db/schema.sql and then db/seed.sql run with ON_ERROR_STOP on an empty
# database; exactly four services, each with the same values as in services.repository.ts
# (price in kopiyky); s1-s3 active and s4 inactive; a second reset (schema + seed again) gives the
# same four rows; seed.sql leaves the table's structure as schema.sql made it (data only);
# your booking_api database holds the same four rows.
# Works in its own temporary database (booking_api_test_seed): booking_api is only read, never changed.
# Usage: bash tests/test-seed.sh   (run from any folder; the PostgreSQL server must be running)

cd "$(dirname "$0")/.." || exit 1

SCHEMA="db/schema.sql"
SEED="db/seed.sql"
TEST_DB="booking_api_test_seed"
TMP=$(mktemp -d)
PASS=0
FAIL=0

# -X: ignore ~/.psqlrc, so your own psql settings can't change the output
# -q: no replies like INSERT 0 4; -A -t: plain values only, columns separated by |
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

# sql <database> <statement>: runs one statement and prints the result.
sql() {
  "${PSQL[@]}" -d "$1" -c "$2" 2>&1
}

# reset: runs db/schema.sql, then db/seed.sql, in the test database; output in $TMP/reset.out.
reset() {
  "${PSQL[@]}" -d "$TEST_DB" -f "$SCHEMA" -f "$SEED" > "$TMP/reset.out" 2>&1
}

# structure: columns (name, type, nullable, default) and the primary key of services.
structure() {
  sql "$TEST_DB" "SELECT string_agg(column_name || ':' || data_type || ':' || is_nullable || ':'
    || coalesce(column_default, '-'), ' ' ORDER BY column_name)
    FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'services';"
  sql "$TEST_DB" "SELECT string_agg(a.attname, ' ')
    FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey)
    WHERE i.indrelid = 'public.services'::regclass AND i.indisprimary;"
}

finish() {
  echo
  echo "Passed: $PASS, failed: $FAIL"
  [[ $FAIL -eq 0 ]]
  exit
}

# The rows as they are in services.repository.ts: id|name|duration_minutes|price|active
EXPECTED_S1="s1|Haircut|90|150000|t"
EXPECTED_S2="s2|Beard Trim|30|75000|t"
EXPECTED_S3="s3|Hair Coloring|120|350000|t"
EXPECTED_S4="s4|Scalp Treatment|45|120000|f"
ROW="SELECT id, name, duration_minutes, price, active FROM services"

if ! pg_isready -q; then
  echo "PostgreSQL is not accepting connections. Start it (brew services start postgresql@18) and run again."
  exit 1
fi

echo "--- File"

if [[ -f "$SEED" ]]; then
  pass "#1 $SEED exists"
else
  fail "#1 $SEED exists: not found"
  finish
fi

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $TEST_DB;" > /dev/null 2>&1
if ! "${PSQL[@]}" -d postgres -c "CREATE DATABASE $TEST_DB;" > "$TMP/create.out" 2>&1; then
  echo "Could not create the test database $TEST_DB:"
  cat "$TMP/create.out"
  exit 1
fi

echo
echo "--- Schema, then seed, on an empty database"

# The structure schema.sql alone creates, to compare with after the seed (#9).
"${PSQL[@]}" -d "$TEST_DB" -f "$SCHEMA" > /dev/null 2>&1
SCHEMA_STRUCTURE=$(structure)

if reset; then
  pass "#2 $SCHEMA then $SEED run with ON_ERROR_STOP"
else
  fail "#2 $SCHEMA then $SEED run with ON_ERROR_STOP: psql said:"
  cat "$TMP/reset.out"
  finish
fi

check "#3 exactly four services" "$(sql "$TEST_DB" "SELECT count(*) FROM services;")" "4"
check "#4 s1" "$(sql "$TEST_DB" "$ROW WHERE id = 's1';")" "$EXPECTED_S1"
check "#5 s2" "$(sql "$TEST_DB" "$ROW WHERE id = 's2';")" "$EXPECTED_S2"
check "#6 s3" "$(sql "$TEST_DB" "$ROW WHERE id = 's3';")" "$EXPECTED_S3"
check "#7 s4 (inactive)" "$(sql "$TEST_DB" "$ROW WHERE id = 's4';")" "$EXPECTED_S4"

check "#8 active services are s1, s2, s3" \
  "$(sql "$TEST_DB" "SELECT string_agg(id, ' ' ORDER BY id) FROM services WHERE active = true;")" \
  "s1 s2 s3"

check "#9 $SEED only adds rows: the table's structure is the one $SCHEMA made" \
  "$(structure)" "$SCHEMA_STRUCTURE"

echo
echo "--- Second reset"

if reset; then
  check "#10 schema + seed again: still exactly four services" \
    "$(sql "$TEST_DB" "SELECT count(*) FROM services;")" "4"
else
  fail "#10 schema + seed again: still exactly four services: psql said:"
  cat "$TMP/reset.out"
fi

echo
echo "--- Your database"

if "${PSQL[@]}" -d booking_api -c "SELECT 1;" > /dev/null 2>&1; then
  check "#11 the booking_api database holds the same four services" \
    "$(sql booking_api "$ROW ORDER BY id;" | tr '\n' ' ')" \
    "$EXPECTED_S1 $EXPECTED_S2 $EXPECTED_S3 $EXPECTED_S4 "
else
  fail "#11 the booking_api database holds the same four services: can't connect to booking_api (does it exist?)"
fi

finish
