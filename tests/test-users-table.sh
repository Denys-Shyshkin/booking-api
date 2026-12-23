#!/usr/bin/env bash
# Lesson 3.2, homework 2a: db/schema.sql creates the users table.
# Checks: the file runs with ON_ERROR_STOP on an empty database; the table has exactly the five
# columns with the right types, all NOT NULL, id as the primary key; id, role and created_at are
# filled in by the database; a duplicate email, an email with capital letters, an empty name, an
# unknown role and a missing email are rejected; the services table is still there; the file can
# run a second time; your booking_api database has the table and still holds the four services.
# Works in its own temporary database (booking_api_test_users): booking_api is only read, never changed.
# Usage: bash tests/test-users-table.sh   (run from any folder; the PostgreSQL server must be running)

cd "$(dirname "$0")/.." || exit 1

SCHEMA="db/schema.sql"
TEST_DB="booking_api_test_users"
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
    fail "$1: expected an error with '$3', got: ${out:-no error (the row was saved)}"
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

if [[ "$(sql "SELECT to_regclass('public.users') IS NOT NULL;")" == "t" ]]; then
  pass "#2 the users table exists"
else
  fail "#2 the users table exists: not found"
  finish
fi

COLUMNS=$(sql "SELECT string_agg(column_name || ':' || data_type, ', ' ORDER BY column_name)
  FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'users';")
check "#3 exactly these columns and types" "$COLUMNS" \
  "created_at:timestamp with time zone, email:text, id:uuid, name:text, role:text"

NULLABLE=$(sql "SELECT coalesce(string_agg(column_name, ' ' ORDER BY column_name), 'none')
  FROM information_schema.columns
  WHERE table_schema = 'public' AND table_name = 'users' AND is_nullable = 'YES';")
check "#4 every column is NOT NULL (nullable columns)" "$NULLABLE" "none"

PRIMARY_KEY=$(sql "SELECT string_agg(a.attname, ' ')
  FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey)
  WHERE i.indrelid = 'public.users'::regclass AND i.indisprimary;")
check "#5 the primary key is id" "$PRIMARY_KEY" "id"

echo
echo "--- Values filled in by the database"

check "#6 a user with only a name and an email gets an id, the role client and the current time" \
  "$(sql "INSERT INTO users (name, email) VALUES ('Test One', 'one@example.com')
    RETURNING id IS NOT NULL, role, created_at = now();")" "t|client|t"

check "#7 a second user gets a different id" \
  "$(sql "INSERT INTO users (name, email) VALUES ('Test Two', 'two@example.com');
    SELECT count(DISTINCT id) FROM users;")" "2"

check "#8 the role admin is accepted" \
  "$(sql "INSERT INTO users (name, email, role) VALUES ('Test Admin', 'admin@example.com', 'admin')
    RETURNING role;")" "admin"

echo
echo "--- Rejected rows"

rejected "#9 a duplicate email" \
  "INSERT INTO users (name, email) VALUES ('Copy', 'one@example.com');" "duplicate key"
rejected "#10 an email with capital letters" \
  "INSERT INTO users (name, email) VALUES ('Capital', 'Capital@Example.com');" "check constraint"
rejected "#11 an empty name" \
  "INSERT INTO users (name, email) VALUES ('', 'empty@example.com');" "check constraint"
rejected "#12 an unknown role" \
  "INSERT INTO users (name, email, role) VALUES ('Typo', 'typo@example.com', 'amdin');" "check constraint"
rejected "#13 a missing email" \
  "INSERT INTO users (name) VALUES ('No Email');" "not-null"

echo
echo "--- The rest of the schema"

check "#14 the services table is still created" \
  "$(sql "SELECT to_regclass('public.services') IS NOT NULL;")" "t"

if run_schema; then
  check "#15 $SCHEMA runs a second time and starts from an empty users table" \
    "$(sql "SELECT count(*) FROM users;")" "0"
else
  fail "#15 $SCHEMA runs a second time: psql said:"
  cat "$TMP/schema.out"
fi

echo
echo "--- Your database"

if "${PSQL[@]}" -d booking_api -c "SELECT 1;" > /dev/null 2>&1; then
  check "#16 booking_api has the users table" \
    "$("${PSQL[@]}" -d booking_api -c "SELECT to_regclass('public.users') IS NOT NULL;" 2>&1)" "t"
  check "#17 booking_api still holds the four services" \
    "$("${PSQL[@]}" -d booking_api -c "SELECT count(*) FROM services;" 2>&1)" "4"
else
  fail "#16 booking_api has the users table: can't connect to booking_api (does it exist?)"
  fail "#17 booking_api still holds the four services: can't connect to booking_api"
fi

finish
