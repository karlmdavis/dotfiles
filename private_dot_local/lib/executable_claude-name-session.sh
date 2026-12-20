#!/bin/sh
# claude-name-session.sh — Claude Code UserPromptSubmit hook that names sessions
# "<project>: <description>".
#
# Purpose:
#   Claude Code gives a session a generated name such as `jump-workstation-lock-screen`.
#   This hook turns that into `local-it: jump workstation lock screen`, the pattern
#   otherwise applied by hand with `/rename`.
#
# How it works:
#   - Configured in ~/.claude/settings.json under `hooks.UserPromptSubmit` (exec form,
#     `"args": []`). Claude Code pipes a JSON payload on stdin with `cwd`,
#     `transcript_path` and, when the session has a custom title, `session_title`.
#   - A session that already has a custom title (from `/rename`, `--name`, or an earlier
#     run of this hook) is left alone.
#   - The description is the last generated title recorded in the transcript, as an
#     `{"type":"ai-title","aiTitle":...}` line, lowercased with hyphens turned to spaces.
#     Claude Code writes that line in the background after the first prompt, so the name
#     normally lands on the second prompt; a one-prompt session keeps its generated name.
#   - The project is the repository's name when `cwd` is inside a git repository, so a
#     worktree or a subdirectory is named after the repository and not after its own
#     folder: the last part of the `origin` URL, or without an origin the main
#     repository's directory name. Outside a repository it is the name of `cwd`.
#     A trailing `.git` is dropped.
#   - The name is returned as `hookSpecificOutput.sessionTitle`, which Claude Code treats
#     like `/rename`.
#
# This script runs on every prompt in every project and must never get in the way of
# one: whatever goes wrong (jq missing, unreadable transcript, malformed payload), it
# prints nothing and exits 0. Exit 2 would block the prompt, so it is never used.
#
# Tested by test/claude/claude-name-session.bats; linted by `mise run lint`.
# POSIX sh only (`shellcheck --shell sh`); no bashisms.
#
# Dependencies: jq. git is optional (without it the project is the name of `cwd`).

set -u

command -v jq >/dev/null 2>&1 || exit 0

input=$(cat) || exit 0

# One jq call per field: a title or path may contain any character, tabs included.
field() {
  printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null
}

# A title that is already set always wins.
session_title=$(field '.session_title') || exit 0
[ -z "$session_title" ] || exit 0

cwd=$(field '.cwd') || exit 0
transcript=$(field '.transcript_path') || exit 0
[ -n "$cwd" ] || exit 0
[ -n "$transcript" ] || exit 0
[ -r "$transcript" ] || exit 0

# --------------------------------------------------------------------------- #
# Description: the last generated title in the transcript.
# --------------------------------------------------------------------------- #
# grep first, since a transcript can run to many megabytes and jq would parse all of it.
# The pattern only narrows the lines; jq then checks the type properly.
description=$(
  grep -F '"ai-title"' "$transcript" 2>/dev/null \
    | tail -n 1 \
    | jq -r 'select(.type == "ai-title") | .aiTitle // empty' 2>/dev/null \
    | tr '[:upper:]' '[:lower:]' \
    | tr -s '-' ' ' \
    | sed 's/^ *//; s/ *$//'
) || exit 0
[ -n "$description" ] || exit 0

# --------------------------------------------------------------------------- #
# Project: the origin repository's name, else the main repository's directory, else
# the working directory.
# --------------------------------------------------------------------------- #
project_dir=$cwd
if command -v git >/dev/null 2>&1; then
  # The origin URL names the project even when the checkout's folder does not (this
  # repository is `dotfiles` but lives in a folder called `chezmoi`). Trailing slashes
  # are dropped so that basename sees the repository and not an empty component.
  origin=$(git -C "$cwd" remote get-url origin 2>/dev/null) || origin=""
  while [ "${origin%/}" != "$origin" ]; do origin=${origin%/}; done
  if [ -n "$origin" ]; then
    # scp-style URLs (`host:repo.git`) have no slash before the repository name.
    project_dir=${origin##*:}
  else
    # For a worktree this is the main repository's `.git`, not the worktree's own.
    common_dir=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) \
      || common_dir=""
    case "$common_dir" in
      */.git) project_dir=${common_dir%/.git} ;;
      # Bare repositories, submodules and anything unexpected fall back to `cwd`.
    esac
  fi
fi

project=$(basename "$project_dir")
project=${project%.git}
[ -n "$project" ] || exit 0

jq -c -n --arg title "$project: $description" \
  '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", sessionTitle: $title}}' 2>/dev/null
exit 0
