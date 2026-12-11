#!/usr/bin/env bash
set -euo pipefail

bash test-bookings.sh
bash test-errors.sh
bash test-express.sh
bash test-json.sh
bash test-paths.sh
bash test-routing.sh
bash test-storage.sh
bash test-trailing-slash.sh
bash test-services-router.sh
bash test-bookings-router.sh