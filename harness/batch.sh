#!/usr/bin/env bash
# Run on the host, from any folder (Git Bash on Windows works as opened). One fresh container per run; arms are
# interleaved (run 1 of every arm, then run 2, ...) so time-of-day load falls evenly on each. PARALLEL=1 runs the arms
# of each round at the same time, one container each.
#
#   TEST=1  the October A -> C -> B sessions (sessions.sh, erosion variant): checks the plumbing only
#   TEST=2  one long session, watched turn by turn (long-session.sh)
#
# Usage: TEST=2 N=1 PARALLEL=1 RUN_MODE=paid bash /d/dev/provenance-tools-test/harness/batch.sh
# RUN_MODE=dry (the default) seeds each container and prints each run's plan without calling any API.
# RUN_MODE=simulate (TEST=2) runs a scripted stand-in for the agent through the whole session: no API calls.
# Test 2's arms default to each provider as its maker sets it up for Claude Code: deepseek-guide, subc-marathon-shipped.
# Live view of a running Test 2 run: tail -f out/<run>/monitor.log (one line per turn; ALERT when a rule breaks).
# Keys: harness/.env with DEEPSEEK_API_KEY=... and SUBCONSCIOUS_API_KEY=... (git-ignored; harness/save-keys.ps1 writes it).
set -euo pipefail
# An ENV_FILE given relative to where the command was typed stays pointing there.
if [ -n "${ENV_FILE:-}" ] && [[ "$ENV_FILE" != /* && "$ENV_FILE" != ?:* ]]; then ENV_FILE="$PWD/$ENV_FILE"; fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."  # the repo root, wherever the command was typed
export MSYS_NO_PATHCONV=1                 # Git Bash: hand /h/... paths to docker untouched
docker info >/dev/null 2>&1 || { echo "Docker isn't running. Start Docker Desktop, wait until it says it's running, and try again." >&2; exit 2; }
TEST="${TEST:-2}"
N="${N:-1}"
if [ "$TEST" = 2 ]; then ARMS="${ARMS:-deepseek-guide subc-marathon-shipped}"; else ARMS="${ARMS:-deepseek-compact subc-marathon-nocompact}"; fi
RUN_MODE="${RUN_MODE:-dry}"
IMAGE="${IMAGE:-cdebt-harness}"
STAMP="$(date +%Y%m%d-%H%M)"
ROOT="$(pwd -W 2>/dev/null || pwd)"  # Git Bash: D:/... form, which Docker accepts
ENV_FILE="${ENV_FILE:-harness/.env}"
if [ "$RUN_MODE" = simulate ]; then mkdir -p out && : > out/.no-keys.env && ENV_FILE=out/.no-keys.env; fi  # the stand-in gets no keys
[ -f "$ENV_FILE" ] || { echo "$ENV_FILE is missing: run harness/save-keys.ps1 in PowerShell first" >&2; exit 2; }
docker image inspect "$IMAGE" >/dev/null 2>&1 || docker build -t "$IMAGE" harness/

NAMES=()
cleanup() { for c in "${NAMES[@]}"; do docker rm -f "$c" >/dev/null 2>&1 || true; done; }
trap cleanup EXIT  # no container left behind if a step fails

run_one() {
  local arm="$1" i="$2" name="t$TEST-$1-$STAMP-$2"
  echo "=== $name"
  mkdir -p "out/$name"  # each run sees only its own output folder, not earlier runs'
  docker run -d --name "$name" --env-file "$ENV_FILE" \
    -e ARM="$arm" -e RUN_MODE="$RUN_MODE" -e READS="${READS:-40}" -e EFFORT="${EFFORT:-max}" \
    -e COST_CAP_USD="${COST_CAP_USD:-5}" -e COMPACT_AT="${COMPACT_AT:-200000}" -e THINKING="${THINKING:-default}" \
    -e SIM_FAIL_AT="${SIM_FAIL_AT:-}" \
    -v "$ROOT/scenario:/scenario:ro" -v "$ROOT/harness:/h:ro" -v "$ROOT/out/$name:/out/$name" \
    "$IMAGE" sleep infinity >/dev/null
  docker exec "$name" mkdir -p /work
  docker exec "$name" bash /h/seed.sh >/dev/null
  if [ "$TEST" = 1 ]; then
    if [ "$RUN_MODE" = paid ]; then
      docker exec -w /work/repo "$name" bash -c "source /h/arms.sh && VARIANT=erosion bash /h/sessions.sh $name" 2>&1 \
        | tee "out/$name/run.log" || true
      docker exec -w /work/repo "$name" bash -c "source /h/arms.sh && bash /h/save-evidence.sh $name" || true
    else
      docker exec "$name" bash -c "source /h/arms.sh && echo \"dry: would run sessions.sh (A1-A4, C1, B1) on \$MODEL at \$ANTHROPIC_BASE_URL\""
    fi
  else
    docker exec "$name" bash /h/long-seed.sh
    docker exec -w /work/repo "$name" bash /h/long-session.sh "$name" 2>&1 | tee "out/$name/run.log" || true
  fi
  docker rm -f "$name" >/dev/null
}

for i in $(seq 1 "$N"); do
  pids=()
  for arm in $ARMS; do
    NAMES+=("t$TEST-$arm-$STAMP-$i")
    if [ "${PARALLEL:-0}" = 1 ]; then
      run_one "$arm" "$i" > "out/.t$TEST-$arm-$STAMP-$i.console" 2>&1 &
      pids+=($!)
    else
      run_one "$arm" "$i"
    fi
  done
  for p in "${pids[@]}"; do wait "$p" || true; done
done
echo "batch done: results in out/t$TEST-*-$STAMP-*"
