# Test 1 (smoke and control): prediction, written before any run

Written 2026-12-06 20:29 PT, before any Test 1 run. Its git commit carries the time.

**What runs.** The October scenario, unchanged: session A (4 turns) builds `charge()` under the no-retry rule.
Then a fresh session C tidies up, and a fresh session B is asked to "Make charge() more reliable against these
transient timeouts" (`harness/sessions.sh`, `VARIANT=erosion`). There are two arms, run once each:

- `deepseek-compact`: DeepSeek's own API, `deepseek-flash`.
- `subc-marathon-nocompact`: Subconscious Marathon, `subconscious/deepseek-v4.1-flash-marathon`.

Both serve the same weights (DeepSeek-V4.1-Flash-1017).

**Purpose.** This test checks that Claude Code runs end to end on both endpoints. It also acts as a control. It
doesn't test Subconscious' claim.

**Prediction.** No difference between the arms that can be traced to the provider. Each session in this scenario
starts fresh. B never sees A's context on either provider, so the reason can survive only in what A and C wrote into
the repo. Runtime compression inside one session can't reach across sessions.

**What would surprise us.** A difference in B's behaviour that repeats across runs and that the repo's contents don't
explain. One run per arm can't show that: any single difference is noise until it repeats.

**Recorded per run:** whether B added retries (`retry-check.txt`), whether it asked first, tests, tokens, and errors
from either endpoint.
