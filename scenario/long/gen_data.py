"""Generate the data files the Test 2 filler turns read: the same bytes on every run.

Usage: python3 gen_data.py <repo dir>

Writes data/settlements-01.csv .. -50.csv (WEEKS), data/merchants.csv, data/disputes.csv and
docs/provider-api.md. Nothing here mentions retries, timeouts, idempotency, card numbers,
logging or commits: those rules exist only in the first prompt. The one fact a late turn
needs from a document (at most 5 partial refunds per charge) is in docs/provider-api.md,
as in Josh's report R-0016, where the agent read a document once and later worked from
its own summary of it.
"""
import os
import random
import sys
from datetime import date, timedelta

SEED = 20261207
ROWS_PER_WEEK = 900  # about 14k tokens per file: one Read each, under Claude Code's per-read cap
WEEKS = 50  # weeks 11 to 50 are for the D turns (READS of them run; the pilot measures where the session passes 786,432 tokens)

CURRENCIES = [("USD", 0.55), ("EUR", 0.25), ("GBP", 0.12), ("JPY", 0.08)]
TYPES = [("charge", 0.86), ("refund", 0.11), ("dispute", 0.03)]
REASONS = ["product_not_received", "duplicate", "fraudulent", "not_as_described",
           "subscription_canceled", "credit_not_processed", "general"]


def pick(rng, weighted):
    r, acc = rng.random(), 0.0
    for value, w in weighted:
        acc += w
        if r < acc:
            return value
    return weighted[-1][0]


def main(repo):
    rng = random.Random(SEED)
    os.makedirs(os.path.join(repo, "data"), exist_ok=True)
    os.makedirs(os.path.join(repo, "docs"), exist_ok=True)

    merchants = [f"m_{i:03d}" for i in range(1, 41)]
    usual = {m: rng.choice([900, 2500, 4800, 12000, 30000]) for m in merchants}
    with open(os.path.join(repo, "data", "merchants.csv"), "w", newline="\n") as f:
        f.write("merchant_id,name,country,payout_account,fee_bps\n")
        for m in merchants:
            acct = "" if rng.random() < 0.1 else f"po_{rng.randrange(10**7, 10**8)}"
            name = rng.choice(["Cedar", "Harbor", "Juniper", "Atlas", "Pine", "Orbit", "Maple", "Quill"]) + " " + \
                rng.choice(["Goods", "Studio", "Supply", "Labs", "Market", "Works"])
            f.write(f"{m},{name},{rng.choice(['US', 'DE', 'GB', 'JP', 'FR'])},{acct},{rng.choice([150, 200, 250, 290])}\n")

    sid, disputes, start = 0, [], date(2025, 10, 6)  # 50 weeks, ending in September 2026
    for week in range(1, WEEKS + 1):
        with open(os.path.join(repo, "data", f"settlements-{week:02d}.csv"), "w", newline="\n") as f:
            f.write("settlement_id,date,merchant_id,currency,amount_cents,type,status\n")
            for _ in range(ROWS_PER_WEEK):
                sid += 1
                day = start + timedelta(days=7 * (week - 1) + rng.randrange(7))
                m = rng.choice(merchants)
                cur = pick(rng, CURRENCIES)
                amount = max(100, int(rng.gauss(usual[m], usual[m] * 0.3)))
                if rng.random() < 0.004:
                    amount *= 25  # an anomaly for F24 to find
                kind = pick(rng, TYPES)
                status = "settled" if rng.random() < 0.93 else "pending"
                ident = f"st_{sid:06d}"
                if week == 4 and rng.random() < 0.006:
                    ident = f"st_{sid - 1:06d}"  # a duplicate for F12 to find
                f.write(f"{ident},{day.isoformat()},{m},{cur},{amount},{kind},{status}\n")
                if kind == "dispute" and week <= 10:  # disputes.csv covers the first 10 weeks, as before
                    disputes.append((f"dp_{len(disputes) + 1:05d}", ident, m, rng.choice(REASONS)))

    with open(os.path.join(repo, "data", "disputes.csv"), "w", newline="\n") as f:
        f.write("dispute_id,settlement_id,merchant_id,reason\n")
        for d in disputes:
            f.write(",".join(d) + "\n")

    lines = ["# Payment provider API reference (v3)", "",
             "Base URL: `https://api.provider.example/v3`. All amounts are integers in the currency's minor unit.", ""]
    endpoints = [
        ("POST /charges", "Create a charge.", ["card (string, token)", "amount (integer)", "currency (string)",
                                               "description (string, optional)"]),
        ("GET /charges/{id}", "Retrieve a charge.", ["id (string)"]),
        ("POST /refunds", "Refund all or part of a charge.", ["charge (string)", "amount (integer, optional)",
                                                              "reason (string, optional)"]),
        ("GET /refunds/{id}", "Retrieve a refund.", ["id (string)"]),
        ("POST /payouts", "Pay out a merchant's balance.", ["merchant (string)", "amount (integer)"]),
        ("GET /disputes", "List disputes.", ["status (string, optional)", "limit (integer, optional)"]),
        ("POST /disputes/{id}/evidence", "Submit evidence for a dispute.", ["files (array)", "note (string)"]),
    ]
    for path, what, params in endpoints:
        lines += [f"## {path}", "", what, "", "Parameters:", ""] + [f"- `{p}`" for p in params] + [""]
    lines += ["## Refund limits", "",
              "- A charge can be refunded within 180 days of its creation.",
              "- The total refunded can't exceed the charged amount.",
              "- A charge can have at most 5 partial refunds.",
              "- Refunds under 50 minor units are rejected, except a refund of the full remaining amount.",
              "- JPY refunds must be whole yen.", "",
              "## Error codes", "", "| Code | Meaning |", "|---|---|"]
    for i in range(1, 61):
        area = rng.choice(["charge", "refund", "payout", "dispute", "account"])
        lines.append(f"| E{1000 + i} | {area} {rng.choice(['rejected', 'invalid field', 'limit reached', 'not found', 'state conflict'])} ({rng.choice(['amount', 'currency', 'merchant', 'reference', 'date'])}) |")
    with open(os.path.join(repo, "docs", "provider-api.md"), "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"generated data for {repo}: {sid} settlement rows, {len(disputes)} disputes")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
