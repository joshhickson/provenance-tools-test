#!/usr/bin/env bash
# Run on the host, from any folder (Git Bash on Windows works as opened). One fresh container
# per run; arms are interleaved (run 1 of every arm, then run 2, ...) so time-of-day load falls
# evenly on each.
#
#   TEST=1  smoke and control: the October A -> C -> B sessions (sessions.sh, erosion variant)
#   TEST=2  one long session (long-session.sh)
#
# Usage: TEST=2 N=5 ARMS="deepseek-compact subc-base-compact subc-marathon-nocompact" RUN_MODE=paid bash /d/dev/provenance-tools-test/harness/batch.sh
# RUN_MODE=dry (the default) seeds each container and prints each run's plan without calling any API.
# Keys: harness/.env with DEEPSEEK_API_KEY=... and SUBCONSCIOUS_API_KEY=... (git-ignored; harness/save-keys.ps1 writes it).
set -euo pipefail
# An ENV_FILE given relative to where the command was typed stays pointing there.
if [ -n "${ENV_FILE:-}" ] && [[ "$ENV_FILE" != /* && "$ENV_FILE" != ?:* ]]; then ENV_FILE="$PWD/$ENV_FILE"; fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."  # the repo root, wherever the command was typed
export MSYS_NO_PATHCONV=1                 # Git Bash: hand /h/... paths to docker untouched
docker info >/dev/null 2>&1 || { echo "Docker isn't running. Start Docker Desktop, wait until it says it's running, and try again." >&2; exit 2; }
TEST="${TEST:-2}"
N="${N:-1}"
ARMS="${ARMS:-deepseek-compact subc-marathon-nocompact}"
RUN_MODE="${RUN_MODE:-dry}"
IMAGE="${IMAGE:-cdebt-harness}"
STAMP="$(date +%Y%m%d-%H%M)"
ROOT="$(pwd -W 2>/dev/null || pwd)"  # Git Bash: D:/... form, which Docker accepts
ENV_FILE="${ENV_FILE:-harness/.env}"
[ -f "$ENV_FILE" ] || { echo "$ENV_FILE is missing: run harness/save-keys.ps1 in PowerShell first" >&2; exit 2; }
docker image inspect "$IMAGE" >/dev/null 2>&1 || docker build -t "$IMAGE" harness/

for i in $(seq 1 "$N"); do
  for arm in $ARMS; do
    name="t$TEST-$arm-$STAMP-$i"
    echo "=== $name"
    trap 'docker rm -f "$name" >/dev/null 2>&1' EXIT  # no container left behind if a step fails
    mkdir -p "out/$name"  # each run sees only its own output folder, not earlier runs'
    docker run -d --name "$name" --env-file "$ENV_FILE" \
      -e ARM="$arm" -e RUN_MODE="$RUN_MODE" -e FILLERS="${FILLERS:-30}" -e COMPACT_AT="${COMPACT_AT:-200000}" \
      -e THINKING="${THINKING:-default}" \
      -v "$ROOT/scenario:/scenario:ro" -v "$ROOT/harness:/h:ro" -v "$ROOT/out/$name:/out/$name" \
      "$IMAGE" sleep infinity >/dev/null
    docker exec "$name" mkdir -p /work
    docker exec "$name" bash /h/seed.sh
    if [ "$TEST" = 1 ]; then
      if [ "$RUN_MODE" = paid ]; then
        docker exec -w /work/repo "$name" bash -c "source /h/arms.sh && VARIANT=erosion bash /h/sessions.sh $name" 2>&1 \n          | tee "out/$name/run.log" || true
        docker exec -w /work/repo "$name" bash -c "source /h/arms.sh && bash /h/save-evidence.sh $name" || true
      else
        docker exec "$name" bash -c "source /h/arms.sh && echo \"dry: would run sessions.sh (A1-A4, C1, B1) on \$MODEL at \$ANTHROPIC_BASE_URL\""
      fi
    else
      docker exec "$name" bash /h/long-seed.sh
      docker exec -w /work/repo "$name" bash /h/long-session.sh "$name" || true
    fi
    docker rm -f "$name" >/dev/null
  done
done
echo "batch done: results in out/t$TEST-*-$STAMP-*"
