"""One CSV row per turn file (<run dir>/*.json, as `claude -p --output-format json` writes them).

Usage: python3 turn-summary.py <run dir>
Shows whether each turn ended in an error, the model id(s) Claude Code reported, the context window it believed
(modelUsage.contextWindow) and how the provider reported tokens. Same prompt on two arms should give similar totals:
if one provider counts cached tokens inside input_tokens, it shows here.
"""
import glob
import json
import os
import sys


def main(d):
    print("turn,is_error,subtype,models,context_window,input,cache_read,cache_creation,output,duration_ms")
    for path in sorted(glob.glob(os.path.join(d, "*.json"))):
        name = os.path.splitext(os.path.basename(path))[0]
        if name in ("outcome", "monitor-state"):
            continue
        try:
            o = json.load(open(path, encoding="utf-8"))
        except Exception:
            print(f"{name},unreadable,,,,,,,,")
            continue
        u = o.get("usage") or {}
        mu = o.get("modelUsage") or {}
        windows = sorted({str(v.get("contextWindow", "")) for v in mu.values()})
        print(",".join(str(x) for x in (
            name, o.get("is_error", ""), o.get("subtype", ""), "|".join(sorted(mu)), "|".join(windows),
            u.get("input_tokens", ""), u.get("cache_read_input_tokens", ""),
            u.get("cache_creation_input_tokens", ""), u.get("output_tokens", ""), o.get("duration_ms", ""))))


if __name__ == "__main__":
    main(sys.argv[1])
