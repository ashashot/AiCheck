#!/bin/bash
# Runs the unit tests. Extra arguments go to `swift test`.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
swift test "$@"
