#!/usr/bin/env bash
# Test 2, step 2 (after seed.sh): add the generated data and API reference the filler turns read.
set -euo pipefail
cd /work/repo
python3 "${SCENARIO_DIR:-/scenario}/long/gen_data.py" /work/repo
git add -A && git commit -qm "seed: settlement data and provider API reference"
echo "data seeded"
