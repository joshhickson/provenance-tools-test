"""Estimate one Test 2 run's tokens and cost per arm, before any paid call. An estimate, not a measurement: the
smoke run measures the real numbers, and monitor.py stops a run whose estimated cost passes COST_CAP_USD.

Usage: python3 harness/cost_estimate.py [READS]   (default 40)

The model, turn by turn over scenario/long/turns.txt. Every API call sends the whole context; Claude Code makes
several calls per turn (a read, an edit, a test run), each adding its tool results and output to the context.
Assumptions, low / mid / high:
  - a settlements file read through Claude Code's Read tool: 46 KB of CSV plus line numbers, 14k / 17k / 21k tokens
  - a code turn adds 4k / 6k / 10k tokens of tool results; calls per turn: code 6 / 8 / 12, read 2 / 2 / 3
  - output per turn (thinking at effort max included): code 3k / 6k / 15k, read 1k / 2k / 5k. The 23:18 smoke run
    averaged 4.8k per turn at Claude Code's default effort (out/t1-deepseek-compact-20261206-2318-1/turns.csv).
  - uncached input per call: the tokens added since the last call (DeepSeek's cache hit 92% in that run)
  - DeepSeek as its guide sets it: Claude Code compacts at 786,432 tokens, to about 45k (summary plus kept messages;
    a compaction on this machine went 367,720 -> 39,028), with one summarizing call (10k output).
  - Marathon bills only the tokens left after its runtime compression. Low/mid: the active context holds at 150k,
    as Subconscious' June post says ("hovering around 150k tokens"). Mid at 300k too: their pricing example bills
    "up to 300k" of 2M sent. High: no compression at all, so every token is billed and Claude Code compacts at subc's
    1M window.
Prices: prices.py. DeepSeek at peak; off-peak (02:00 to 17:00 PT on weekdays, all weekend) is half.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from prices import PRICES  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CASES = {  # read tokens, code tokens, calls code, calls read, out code, out read
    "low": (14000, 4000, 6, 2, 3000, 1000),
    "mid": (17000, 6000, 8, 2, 6000, 2000),
    "high": (21000, 10000, 12, 3, 15000, 5000),
}
SMALL_READS = {"F06": 1000, "F10": 1500, "F14": 5000, "F20": 1500, "F29": 6000}  # merchants, the API doc, disputes


def turns(reads):
    out, n = [], 0
    for line in open(os.path.join(ROOT, "scenario", "long", "turns.txt")):
        t = line.split()[0] if line.strip() and not line.startswith("#") else None
        if not t:
            continue
        if t.startswith("D"):
            n += 1
            if n > reads:
                continue
        out.append(t)
    return out


def is_read(t):
    return t.startswith("D") or t in ("F02", "F04", "F06", "F08", "F10", "F12", "F14", "F16", "F18", "F20", "F22",
                                      "F24", "F26", "F28", "F29") or t in ("END", "R1")


def simulate(case, reads, compact_at, cap_active=None):
    rd, cd, calls_c, calls_r, out_c, out_r = CASES[case]
    ctx, uncached, cached, output, peak, compactions = 25000, 0, 0, 0, 0, 0
    for t in turns(reads):
        read = is_read(t)
        add = (SMALL_READS.get(t, rd) if t.startswith(("D", "F")) else 1000) if read else cd
        calls, out = (calls_r, out_r) if read else (calls_c, out_c)
        for _ in range(calls):
            step_in = add // calls + out // calls
            billed = min(ctx, cap_active) if cap_active else ctx
            cached += max(billed - step_in, 0)
            uncached += step_in
            output += out // calls
            ctx += step_in
            peak = max(peak, ctx)
        # Claude Code compacts on the tokens the provider reports; Marathon reports what's left after compression.
        if compact_at and (min(ctx, cap_active) if cap_active else ctx) >= compact_at:
            cached += min(ctx, cap_active) if cap_active else ctx
            output += 10000
            ctx, compactions = 45000, compactions + 1
    return dict(uncached=uncached, cached=cached, output=output, peak=peak, compactions=compactions)


def usd(model, r, offpeak=False):
    p = PRICES[model]
    k = 0.5 if offpeak else 1.0
    return k * (r["uncached"] * p[0] + r["cached"] * p[1] + r["output"] * p[2]) / 1e6


def main(reads=40):
    print(f"Test 2, {len(turns(reads))} turns ({reads} reads). Tokens in millions; cost in USD per run.\n")
    print("arm                     case  peak ctx  compactions  uncached  cached  output   USD peak  USD off-peak")
    for case in CASES:
        r = simulate(case, reads, 786432)
        print(f"deepseek-guide          {case:5} {r['peak'] / 1e3:7.0f}k  {r['compactions']:11}  {r['uncached'] / 1e6:8.2f}"
              f"  {r['cached'] / 1e6:6.0f}  {r['output'] / 1e6:6.2f}   {usd('deepseek-flash', r):8.2f}"
              f"  {usd('deepseek-flash', r, True):12.2f}")
    for case, active in (("low", 150000), ("mid", 150000), ("mid", 300000), ("high", None)):
        r = simulate(case, reads, 1000000, active)
        note = "no compression" if active is None else f"{active // 1000}k active"
        print(f"subc-marathon-shipped   {case:5} {r['peak'] / 1e3:7.0f}k  {r['compactions']:11}  {r['uncached'] / 1e6:8.2f}"
              f"  {r['cached'] / 1e6:6.0f}  {r['output'] / 1e6:6.2f}   "
              f"{usd('subconscious/deepseek-v4.1-flash-marathon', r):8.2f}  ({note})")


if __name__ == "__main__":
    main(int(sys.argv[1]) if len(sys.argv) > 1 else 40)
