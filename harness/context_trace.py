"""Print one CSV row for a finished turn: how big the context was and how often it was compacted.

Usage: python3 context_trace.py <turn.json> <turn name>
Reads the session id from Claude Code's JSON output, then that session's transcript under
~/.claude/projects. Context = the last API call's input + cache-read + cache-creation tokens.
Row: turn,session_id,last_context_tokens,max_context_tokens,compactions,turn_input,turn_cached,turn_output,
turn_cache_creation,model (the model id the provider returned on the last call, to show both serve the same one)
"""
import glob
import json
import os
import sys


def main(turn_json, name):
    try:
        out = json.load(open(turn_json, encoding="utf-8"))
    except Exception:
        print(f"{name},,,,,,,,,")
        return
    sid = out.get("session_id", "")
    u = out.get("usage") or {}
    last = peak = compactions = 0
    served = ""
    for path in glob.glob(os.path.expanduser(f"~/.claude/projects/*/{sid}.jsonl")):
        for line in open(path, encoding="utf-8"):
            try:
                e = json.loads(line)
            except ValueError:
                continue
            if e.get("type") == "system" and e.get("subtype") == "compact_boundary":
                compactions += 1
            mu = (e.get("message") or {}).get("usage") if e.get("type") == "assistant" else None
            if mu:
                served = (e.get("message") or {}).get("model", served)
                last = (mu.get("input_tokens") or 0) + (mu.get("cache_read_input_tokens") or 0) + \
                    (mu.get("cache_creation_input_tokens") or 0)
                peak = max(peak, last)
    print(f"{name},{sid},{last},{peak},{compactions},{u.get('input_tokens', '')},"
          f"{u.get('cache_read_input_tokens', '')},{u.get('output_tokens', '')},"
          f"{u.get('cache_creation_input_tokens', '')},{served}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
