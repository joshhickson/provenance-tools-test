#!/usr/bin/env bash
# After a run, inside its container (arms.sh sourced): save what the run's own scripts don't.
# Usage: save-evidence.sh <label>. Writes settings.txt (no keys), turns.csv and transcripts/ into /out/<label>.
set -uo pipefail
OUT="${OUT_DIR:-/out}/${1:?usage: save-evidence.sh <label>}"
H="${HARNESS_DIR:-/h}"
mkdir -p "$OUT"
env | grep -E '^(ARM|MODEL|ANTHROPIC_BASE_URL|ANTHROPIC_MODEL|ANTHROPIC_DEFAULT_.*_MODEL|ANTHROPIC_SMALL_FAST_MODEL|CLAUDE_CODE_[A-Z_]*|DISABLE_[A-Z_]*|ENABLE_[A-Z_]*|THINKING|FILLERS|COMPACT_AT)=' \
  | grep -v -E 'TOKEN=|KEY=' | sort > "$OUT/settings.txt"
claude --version >> "$OUT/settings.txt" 2>&1 || true
python3 "$H/turn-summary.py" "$OUT" > "$OUT/turns.csv" || true
mkdir -p "$OUT/transcripts" && cp -r ~/.claude/projects/. "$OUT/transcripts/" 2>/dev/null || true
echo "evidence saved: $OUT"
