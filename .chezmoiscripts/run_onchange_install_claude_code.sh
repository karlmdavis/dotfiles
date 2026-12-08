#!/bin/bash

##
# Ensures Claude Code is installed, so `claude` is available on every system — its settings, commands
# and skills are already managed here (private_dot_claude/), and are no use without it. Uses Anthropic's
# native installer, which puts a self-updating binary at ~/.local/bin/claude (already on PATH via the
# shared shell-env) and needs neither node nor Homebrew. Idempotent: does nothing if `claude` is already
# present, however it was installed.
#
# Installing is all this does: signing in is interactive, and is left to the first run of `claude`.
#
# This is a run_onchange_ script: chezmoi records its content hash only after a successful (exit 0) run,
# so a failed install is NOT recorded and is retried on the next `chezmoi apply`, while a successful run
# stays quiet in `chezmoi status` until this script's contents change.
##

set -euo pipefail

# Already installed (by the native installer or otherwise) — nothing to do.
if command -v claude >/dev/null 2>&1 || [ -x "$HOME/.local/bin/claude" ]; then
  exit 0
fi

# A failure here aborts `chezmoi apply` loudly (no error swallowing). A network/TLS/cert failure is
# unlikely — pulling the changes to apply already needed a network connection — and an unrecorded
# failure is retried on the next apply (see header).
if ! curl --proto '=https' --tlsv1.2 -fsSL https://claude.ai/install.sh | bash; then
  echo "" >&2
  echo "Claude Code install failed (offline or TLS/cert issue?)." >&2
  echo "To apply the rest of your dotfiles now, continuing past this failure, run:" >&2
  echo "    chezmoi apply --keep-going" >&2
  exit 1
fi
