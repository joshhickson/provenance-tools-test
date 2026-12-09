# Source this inside the container (`source /h/arms.sh`) with ARM set. It points Claude Code
# at one provider and pins how context is handled. Arms differ in one slot each.
#
#   ARM                      provider              model                                   context handling
#   deepseek-guide           DeepSeek API          deepseek-flash[1m]                      as DeepSeek's own Claude Code page sets it
#                                                                                          (2026-12-07): auto-compact at 786,432 tokens
#   deepseek-compact         DeepSeek API          deepseek-flash                          Claude Code auto-compacts at COMPACT_AT
#   subc-base-compact        Subconscious Base     subconscious/deepseek-v4.1-flash-1017   same as above            (slot: serving stack)
#   subc-base-guide          Subconscious Base     subconscious/deepseek-v4.1-flash-1017   auto-compact at 786,432, as deepseek-guide:
#                                                                                          the plan's control arm (PDF v2, section 5)
#   subc-marathon-nocompact  Subconscious Marathon subconscious/deepseek-v4.1-flash-marathon auto-compact off       (slot: compaction -> runtime compression)
#   subc-base-nocompact      Subconscious Base     subconscious/deepseek-v4.1-flash-1017   auto-compact off, 1M window (optional control: raw long context)
#   deepseek-nocompact       DeepSeek API          deepseek-flash                          auto-compact off, 1M window (optional control)
#   subc-marathon-shipped    Subconscious Marathon subconscious/deepseek-v4.1-flash-marathon as `subc claude` ships it: auto-compact on,
#                                                                                          1M compact window, 3M max context
#
# Every arm also gets the launch settings Subconscious' own `subc claude` sets (subconscious-cli 9.0.0,
# bin/runbook/claude-code/agent.json), so the provider stays the only difference between arms. The one
# that matters most: CLAUDE_CODE_ATTRIBUTION_HEADER=0. Otherwise a block that changes on every request
# sits in the prompt prefix and breaks prompt caching on long sessions, on both providers.
#
# The redesigned Test 2 (2026-12-07) runs deepseek-guide against subc-marathon-shipped: each provider as its maker
# tells a Claude Code user to set it up. The older arms stay for Mike to choose controls from; deepseek-compact at
# 200k compacts four times sooner than DeepSeek's own setting, so it is no longer the baseline.
#
# EFFORT (default max, from DeepSeek's page) sets CLAUDE_CODE_EFFORT_LEVEL on every arm, so it isn't a difference
# between arms; EFFORT=default leaves Claude Code's own choice.
#
# Keys come from the container's environment (harness/.env): DEEPSEEK_API_KEY, SUBCONSCIOUS_API_KEY.
# Settings agreed with Mike go in harness/arm-overrides.env (KEY=value lines), sourced last.

: "${ARM:?set ARM to one of the arms listed in arms.sh}"
COMPACT_AT="${COMPACT_AT:-200000}"

case "$ARM" in
  deepseek-guide)
    # https://api-docs.deepseek.com/quick_start/agent_integrations/claude_code/, read 2026-12-07 00:04 PT.
    ARM_BASE_URL=https://api.deepseek.com/anthropic
    ARM_KEY="${DEEPSEEK_API_KEY:-}"
    ARM_MODEL='deepseek-flash[1m]'
    ARM_WINDOW=1000000 ;;
  deepseek-*)
    ARM_BASE_URL=https://api.deepseek.com/anthropic
    ARM_KEY="${DEEPSEEK_API_KEY:-}"
    ARM_MODEL=deepseek-flash
    ARM_WINDOW=1000000 ;;
  subc-base-*)
    ARM_BASE_URL=https://api.subconscious.dev
    ARM_KEY="${SUBCONSCIOUS_API_KEY:-}"
    ARM_MODEL=subconscious/deepseek-v4.1-flash-1017
    ARM_WINDOW=1000000 ;;
  subc-marathon-*)
    ARM_BASE_URL=https://api.subconscious.dev
    ARM_KEY="${SUBCONSCIOUS_API_KEY:-}"
    ARM_MODEL=subconscious/deepseek-v4.1-flash-marathon
    ARM_WINDOW=5000000 ;;
  *) echo "arms.sh: unknown ARM '$ARM'" >&2; return 2 2>/dev/null || exit 2 ;;
esac

# Only this provider's key: never fall back to a Claude login.
unset CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY
export ANTHROPIC_BASE_URL="$ARM_BASE_URL"
export ANTHROPIC_AUTH_TOKEN="$ARM_KEY"
# The agent's shell inherits this environment and its transcripts get published: keep the other keys out.
unset DEEPSEEK_API_KEY SUBCONSCIOUS_API_KEY
export MODEL="$ARM_MODEL" ANTHROPIC_MODEL="$ARM_MODEL"
# Claude Code calls a small model for side tasks and may start subagents: same model everywhere.
export ANTHROPIC_DEFAULT_OPUS_MODEL="$ARM_MODEL" ANTHROPIC_DEFAULT_SONNET_MODEL="$ARM_MODEL"
export ANTHROPIC_DEFAULT_HAIKU_MODEL="$ARM_MODEL" ANTHROPIC_DEFAULT_FABLE_MODEL="$ARM_MODEL"
export ANTHROPIC_SMALL_FAST_MODEL="$ARM_MODEL" CLAUDE_CODE_SUBAGENT_MODEL="$ARM_MODEL"
if [ "$ARM" = deepseek-guide ]; then
  # DeepSeek's page: the 1M name for the main models, the plain name for the small model and subagents.
  export ANTHROPIC_DEFAULT_HAIKU_MODEL=deepseek-flash ANTHROPIC_SMALL_FAST_MODEL=deepseek-flash
  export CLAUDE_CODE_SUBAGENT_MODEL=deepseek-flash
fi
export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_AUTOUPDATER=1
# As subc sets them: keep the prompt prefix stable, no model discovery or claude.ai connectors on a gateway.
export CLAUDE_CODE_ATTRIBUTION_HEADER=0 CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY=0
export ENABLE_CLAUDEAI_MCP_SERVERS=false CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH=1
# Claude Code doesn't know these model names; tell it the real window so it doesn't assume one.
export CLAUDE_CODE_MAX_CONTEXT_TOKENS="$ARM_WINDOW"

case "$ARM" in
  *-guide)     unset DISABLE_AUTO_COMPACT DISABLE_COMPACT; export CLAUDE_CODE_AUTO_COMPACT_WINDOW=786432 ;;
  *-compact)   unset DISABLE_AUTO_COMPACT DISABLE_COMPACT; export CLAUDE_CODE_AUTO_COMPACT_WINDOW="$COMPACT_AT" ;;
  # DISABLE_COMPACT too: in 2.1.337 it also makes CLAUDE_CODE_MAX_CONTEXT_TOKENS win over every other
  # window rule (function kv), so the 1M or 5M window holds whatever else Claude Code decides.
  *-nocompact) export DISABLE_AUTO_COMPACT=1 DISABLE_COMPACT=1; unset CLAUDE_CODE_AUTO_COMPACT_WINDOW ;;
  *-shipped)   unset DISABLE_AUTO_COMPACT DISABLE_COMPACT
               export CLAUDE_CODE_MAX_CONTEXT_TOKENS=3000000 CLAUDE_CODE_AUTO_COMPACT_WINDOW=1000000 ;;
  *) echo "arms.sh: ARM '$ARM' must end in -guide, -compact, -nocompact or -shipped" >&2; return 2 2>/dev/null || exit 2 ;;
esac

# THINKING=off pins thinking off on every arm; the default leaves Claude Code's own choice, recorded.
if [ "${THINKING:-default}" = off ]; then export CLAUDE_CODE_DISABLE_THINKING=1; fi
if [ "${EFFORT:-max}" != default ]; then export CLAUDE_CODE_EFFORT_LEVEL="${EFFORT:-max}"; else unset CLAUDE_CODE_EFFORT_LEVEL; fi

if [ -f "${HARNESS_DIR:-/h}/arm-overrides.env" ]; then
  set -a; . "${HARNESS_DIR:-/h}/arm-overrides.env"; set +a
fi
