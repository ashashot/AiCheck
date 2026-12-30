#!/bin/bash
# Runs the unit tests. Extra arguments go to `swift test`.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
scripts/fetch-engines.sh
scripts/fetch-models.sh
swift test "$@"
