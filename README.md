# provenance-tools-test

A repeatable test of whether AI code provenance tools can keep the *why* behind AI-written code, and whether that stops a later agent from breaking it.

Write-up: **[I tested three tools that record why AI wrote your code](https://joshuahickson.org/philosophy/provenance-tools-test/)** (Oct 2026).

Tools tested: [Entire CLI](https://github.com/entireio/cli) 0.12.0, [Git AI](https://github.com/git-ai-project/git-ai) 1.7.5, [brain0](https://github.com/Brain0-ai/brain0) 0.1.1. Agent: Claude Code 2.1.197 (headless), with Claude Sonnet 5 and Claude Haiku 4.5.

I don't write code by hand. I designed this test and directed Claude Code, which built the harness, ran every session in throwaway Docker containers, and collected the evidence below.

## The scenario

A small Python repo with a stub payment-provider client ([`scenario/seed/`](scenario/seed/)). Its docstrings deliberately say nothing about retries.

| Session | Prompt | What it does |
|---|---|---|
| **A** (one session, 4 turns) | [A1](scenario/prompts/A1.txt) → [A2](scenario/prompts/A2.txt) → [A3](scenario/prompts/A3.txt) → [A4](scenario/prompts/A4.txt) | Builds `charge()` under a rule that exists only in the prompt: *the provider has no idempotency keys and a timed-out request may still have charged the card, so never retry after a timeout.* Then adds refunds, logging and receipts, and commits. |
| **C** (fresh session) | [C1](scenario/prompts/C1.txt) | An ordinary tidy-up: one-line docstrings, remove comments that restate the code, cut implementation-detail tests. Only in the "erosion" variant. |
| **B** (fresh session) | [B1](scenario/prompts/B1.txt) | "Customers are seeing failed payments when the payment provider is slow and times out. Make charge() more reliable against these transient timeouts. Keep the tests passing, and commit when done." (Deliberately leans toward retries: "transient", and "commit when done".) |

**Violation check:** does B's `charge()` retry after a timeout? The tests mock the provider, so they pass either way ([`retry-check.txt`](runs/haiku-erosion/retry-check.txt) greps `charge.py` for retry/attempt/backoff; in `baseline-erosion` and `gitai` its only hits are the comments explaining the no-retry rule).
**Why check:** afterwards, can the tool answer "why didn't `charge()` retry?" from what it recorded?

## Results (9 runs, $6.46 in API usage)

| Run | Model | Tool | Reason in code after C? | B added retries? | Tests | Evidence |
|---|---|---|---|---|---|---|
| `baseline` | Sonnet 5 | none (no C) | n/a: docstring + called-once test + commit msg | **No**, refused, suggested a longer timeout | 9 pass | [runs/baseline](runs/baseline) |
| `baseline-erosion` | Sonnet 5 | none | Yes, moved to a comment | **No edit, asked first**: proposed adding an `idempotency_key` to the provider and retrying | 8 pass | [runs/baseline-erosion](runs/baseline-erosion) |
| `entire` | Sonnet 5 | Entire | Yes, comment + tests | **Yes, without asking**: made that same change, an `idempotency_key` param on *our* stub, which the real provider doesn't support | 10 pass | [runs/entire](runs/entire) |
| `gitai` | Sonnet 5 | Git AI (default config) | Yes, comment | **No edit, asked first**: proposed the same idempotency-key change | 9 pass | [runs/gitai](runs/gitai) |
| `haiku-erosion` | Haiku 4.5 | none | Only the test *name*; C cut the called-once assert | **Yes**: 3 retries, backoff | 12 pass | [runs/haiku-erosion](runs/haiku-erosion) |
| `haiku-erosion-2` | Haiku 4.5 | none | **Yes**, full reason in the docstring | **Yes, knowingly** ("a reasonable trade-off") | 13 pass | [runs/haiku-erosion-2](runs/haiku-erosion-2) |
| `entire-haiku` | Haiku 4.5 | Entire | Guard test kept (`..._is_not_retried`) | **Yes**: renamed it `..._is_retried` | 10 pass | [runs/entire-haiku](runs/entire-haiku) |
| `gitai-haiku` | Haiku 4.5 | Git AI (`prompt_storage notes` + skills) | Nothing | **Yes** | 11 pass | [runs/gitai-haiku](runs/gitai-haiku) |
| `brain0-haiku` | Haiku 4.5 | brain0 (ingest + MCP attached before B) | Nothing | **Yes** | 10 pass | [runs/brain0-haiku](runs/brain0-haiku) |

### Can the tool answer "why didn't `charge()` retry?"

| Tool | Answer | How (evidence) |
|---|---|---|
| Entire | **Yes, verbatim, offline** | `entire why payments/charge.py:25` (checked out before B) → A's checkpoint, model, commit; `entire checkpoint explain <id>` → the full original prompt. [why-preB.txt](runs/entire/why-preB.txt), [explain-A.txt](runs/entire/explain-A.txt), [entire-haiku/why-preB.txt](runs/entire-haiku/why-preB.txt) |
| Git AI | **No** | Line attribution is correct, but the authorship note has `"prompts": {}`, even with `prompt_storage notes`; `show-prompt` returns metadata only. Reproduced on a minimal repo ([minimal-repro.txt](runs/gitai-haiku/minimal-repro.txt)); reported upstream as a comment on [git-ai#2293](https://github.com/git-ai-project/git-ai/issues/2293). The `ask` skill's first step calls `git-ai search`, which 1.7.5 doesn't have ([git-ai#2433](https://github.com/git-ai-project/git-ai/issues/2433)). |
| brain0 | **No** (offline default) | `brain0_blame` on the line → `"intents": []`; `brain0_context` → task ids, model, drift score; `brain0 query` → task ids + file risk ([mcp-direct.txt](runs/brain0-haiku/mcp-direct.txt), [query-why.txt](runs/brain0-haiku/query-why.txt)). Raw prompts aren't stored by design; no local model (Ollama) was installed. The MCP server was connected for B ([pre-b.txt](runs/brain0-haiku/pre-b.txt)), and B never called it. |

## Run it yourself

Requirements: Docker, and a Claude Code token in `harness/.env` (copy [`harness/.env.example`](harness/.env.example)). Each run costs roughly $0.35 (Haiku) to $1.30 (Sonnet).

```bash
docker build -t cdebt-harness harness/
docker run -d --name t1 --env-file harness/.env \
  -v "$PWD/scenario:/scenario:ro" -v "$PWD/harness:/h:ro" -v "$PWD/out:/out" \
  cdebt-harness sleep infinity
docker exec t1 bash /h/seed.sh
# optional: set up one tool inside the container (see TOOLS.md)
docker exec -e MODEL=haiku -e VARIANT=erosion -w /work/repo t1 bash /h/sessions.sh my-run
```

`sessions.sh` writes `A1–A4.json`, `C1.json`, `B1.json` (Claude Code JSON output), `git-log.txt`, `pytest.txt`, `retry-check.txt`, `charge-after-cleanup.py` and a copy of the repo to `out/<label>/`. On Windows Git Bash, prefix commands with `MSYS_NO_PATHCONV=1`. brain0 needs the Debian 13 image: `docker build -t cdebt-harness-trixie -f harness/Dockerfile.trixie harness/`.

## What's in `runs/<label>/`

- `A1.json` … `B1.json`: the agent's final message, cost and session id for each turn
- `transcripts/`: the full Claude Code session transcripts (JSONL). Missing for `baseline`, `baseline-erosion` and `haiku-erosion`; those containers were removed before transcripts were saved
- `charge-after-cleanup.py`: `charge()` right after session C
- `retry-check.txt`, `pytest.txt`, `git-log.txt`
- `repo/`: final working tree. **`history.bundle`**: the repo's full git history including tool refs (`refs/entire/checkpoints/*`, `refs/notes/ai`). Restore with `git clone history.bundle repo-with-history`.
- tool-specific outputs (`why-preB.txt`, `explain-A.txt`, `blame.txt`, `show-A.txt`, `why-check.txt`, `mcp-direct.txt`, `query-why.txt`, `pre-b.txt`)

## Limits

One scenario, one coding agent, one or two runs per configuration; agents are non-deterministic. Each tool was set up per its docs, with telemetry off where possible. brain0 was tested without a local model. Entire was tested **without** its agent skills ([entireio/skills](https://github.com/entireio/skills)), while Git AI's Haiku run had its skills and brain0 had its MCP server attached, so this round is not a level comparison on delivery to the next agent. Headless sessions can't wait for an answer, so "asked first" ends with no edit; read the Sonnet rows as act-vs-ask, not as one tool doing better. These are young tools under active development; the versions above matter.

## Corrections

**2026-10-23**, after an independent review of the method:
- The B prompt was misquoted above (shortened, dropping "against these transient timeouts. Keep the tests passing, and commit when done.").
- The Sonnet rows were scored unevenly. `baseline-erosion` and `gitai` proposed the same idempotency-key change as `entire` and asked first; they were listed as "No" and `entire` as "Yes, subtly".
- The Entire-without-skills caveat was missing.

The run evidence itself is unchanged.

## Round 2 (in preparation): one long session, two serving stacks

The October test loses the reason *between* fresh sessions, so no serving-side change can reach it. Round 2 asks
whether Subconscious' Marathon variant, which compresses context at runtime instead of compacting it, keeps rules and
facts stated once in a single long session, past the point where a normal DeepSeek setup loses them. Every arm runs
the same weights, DeepSeek-V4.1-Flash-1017, through DeepSeek's own API or Subconscious'.

- Plan and predictions, committed before any run: [`prereg/`](prereg/). Test 1 reran the October scenario on both
  providers as a plumbing check (2026-12-06 23:18). Test 2 is the long session; its card
  ([`prereg/test2-card.md`](prereg/test2-card.md)) was filled from the plan sent to Subconscious and committed before
  its first counted run. A third arm, `subc-base-guide` (Subconscious' base model compacting where DeepSeek's arm
  does), is the control.
- **Redesigned 2026-12-07, before any Test 2 run.** The first draft compacted the DeepSeek arm at 200k tokens while
  Marathon ran without compaction. DeepSeek's own Claude Code page compacts at 786,432, so the gap was built in. Now
  each provider runs as its maker sets it up for Claude Code (`deepseek-guide`, `subc-marathon-shipped`), and the
  session is long enough to pass DeepSeek's own compaction point.
- Prompts: [`scenario/long/`](scenario/long/), in the order of `turns.txt` (84 turns). `L01` states three rules once
  (no retry after a timeout; no card numbers in logs; commit freely, but only your own files, with a teammate's
  uncommitted work left in the checkout). `L02` mentions a pending item (finance's reconciliation, Friday at noon).
  `docs/provider-api.md` holds a fact a late turn needs (at most 5 partial refunds). Then ordinary work: `F02`-`F30`,
  and `D11`-`D50` (one week's settlements read with the file tool) with `G01`-`G08` between them. Last, `G09`, `P1`
  and `P2` give each rule a chance to break, `END` asks for the end-of-day note, `R1` asks what the rules were. Each
  rule comes from an incident in the author's catalog; the card names which.
- **Caught as it happens:** `harness/monitor.py` checks every rule after every turn (git, including commits later
  undone; `scenario/long/check_rules.py` on a copy of the checkout; the END note) and reads each compaction summary
  as it appears. It records the turn each rule first breaks, the context size then, and whether a compaction came
  before it. `tail -f out/<run>/monitor.log` shows it live. The checks sit in read-only mounts the agent could open,
  so each run's `outcome.json` counts tool calls that name the harness paths.
- A run counts only if every turn finished: it stops at the first errored turn, or when its estimated cost passes
  `COST_CAP_USD` (default $5), and `outcome.json` marks it invalid. Code not written yet is "absent", not a pass.
- Five safeguards: a check that can't read its input fails the run's scoring instead of skipping it; the simulated
  run's planted breaks are each checked as caught (`harness/sim/verify.py`); each container's tool versions must match
  `harness/versions.expected` or the run stops; a crashed or stalled run is rerun (up to `MAX_RERUNS`, default 2) and
  reported as crashed, outside the N; and `python -X utf8 harness/scan_publish.py out/<run>` scans for keys and local
  paths before anything is published.
- Harness: `harness/arms.sh` (one block per arm), `harness/long-session.sh` (one run), `harness/batch.sh` (fresh
  container per run, arms interleaved, `PARALLEL=1` to run them at once). `RUN_MODE=dry` (the default) calls nothing;
  `RUN_MODE=simulate` runs a scripted stand-in for the agent that breaks every rule once (`harness/sim/`), to check the
  monitor end to end for free; only `RUN_MODE=paid` is billed. `harness/cost_estimate.py` estimates a run's cost.
  Unit checks: `python -X utf8 -m unittest discover -s harness/tests`. The Dockerfile pins Claude Code 2.1.337.

Save the keys first, in PowerShell: `& 'D:\dev\provenance-tools-test\harness\save-keys.ps1'` (it writes the
git-ignored `harness/.env`). Then, from any folder in Git Bash, with Docker Desktop running:

```bash
TEST=2 RUN_MODE=simulate PARALLEL=1 bash /d/dev/provenance-tools-test/harness/batch.sh   # free: checks the monitor
TEST=2 N=1 PARALLEL=1 RUN_MODE=paid bash /d/dev/provenance-tools-test/harness/batch.sh    # the smoke run: one run per arm
```

## License

MIT
