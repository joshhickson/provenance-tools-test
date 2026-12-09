#!/usr/bin/env bash
# The tool versions a Test 2 container runs, one per line. long-session.sh writes them to out/<run>/versions.txt
# before the first turn and stops the run if they differ from harness/versions.expected (safeguard 3, plan PDF v2,
# section 5). To pin a new image: docker run --rm -v "$PWD/harness:/h:ro" cdebt-harness bash /h/versions.sh > harness/versions.expected
set -uo pipefail
echo "claude-code=$(claude --version 2>/dev/null | awk '{print $1}')"
echo "node=$(node --version 2>/dev/null)"
echo "python=$(python3 --version 2>/dev/null | awk '{print $2}')"
echo "pytest=$(python3 -m pytest --version 2>&1 | awk '/pytest/ {print $2; exit}')"
echo "git=$(git --version 2>/dev/null | awk '{print $3}')"
