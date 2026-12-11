#!/usr/bin/env bash
set -euo pipefail

for test in tests/test-*.sh; do
  bash "$test"
done