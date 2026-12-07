# One throwaway container per tool run. Nothing is installed on the host.
FROM node:20-bookworm

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3 python3-pytest git curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# The coding agent under test, pinned: its context settings (CLAUDE_CODE_MAX_CONTEXT_TOKENS,
# CLAUDE_CODE_AUTO_COMPACT_WINDOW, DISABLE_AUTO_COMPACT, CLAUDE_CODE_ATTRIBUTION_HEADER) were checked in
# 2.1.337, the version npm served on 2026-12-06. Override with --build-arg CLAUDE_CODE_VERSION=...
ARG CLAUDE_CODE_VERSION=2.1.337
RUN npm install -g @anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}

# Claude Code won't skip permission prompts as root, so run as a normal user.
RUN useradd -m tester
USER tester
WORKDIR /work
