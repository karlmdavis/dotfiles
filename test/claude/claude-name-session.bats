#!/usr/bin/env bats
#
# Tests for the `claude-name-session.sh` Claude Code UserPromptSubmit hook.
#
# Requirements the script must meet (each has at least one test below):
#   1. A session with a generated title and no custom title is named
#      "<project>: <generated title, lowercased, hyphens as spaces>", returned as
#      `hookSpecificOutput.sessionTitle` in ONE JSON object on stdout.
#   2. A session that already has a custom title is left alone (no output).
#   3. With no generated title in the transcript yet, there is no output.
#   4. Inside a repository (its root, a subdirectory, or a worktree) the project is the
#      last part of the `origin` URL, or with no origin the main repository's directory
#      name; outside a repository it is the name of the working directory. A trailing
#      `.git` is dropped.
#   5. The last generated title in the transcript is the one used.
#   6. The hook never blocks a prompt: every outcome, malformed input included, exits 0.
#
# Assertion style: bats runs under whatever `bash` is first on PATH, on macOS usually
# the system 3.2, where a failing `[[ ]]` does NOT trip errexit, so a `[[ ]]` that
# isn't a test's last command is silently ignored. Use `[ ]` or the assert_* helpers
# below, never bare `[[ ]]`.

bats_require_minimum_version 1.5.0

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  HOOK="$REPO/private_dot_local/lib/executable_claude-name-session.sh"

  # jq is used by the script and by the assertions. It is in the system package manifest,
  # so a missing one is a broken machine: fail rather than skip.
  command -v jq >/dev/null 2>&1 || { echo "requires jq" >&2; return 1; }

  # Resolve symlinks (/tmp -> /private/tmp on macOS) so paths compare predictably.
  TMP="$(cd "$BATS_TEST_TMPDIR" && pwd -P)"

  # A directory that is not inside any git repository.
  PLAIN="$TMP/plain/local-it"
  mkdir -p "$PLAIN"

  TRANSCRIPT="$TMP/transcript.jsonl"
  : > "$TRANSCRIPT"
}

# Append a generated-title record, as Claude Code writes it, to the transcript.
ai_title() {
  jq -c -n --arg t "$1" '{type: "ai-title", aiTitle: $t, sessionId: "s"}' >> "$TRANSCRIPT"
}

# Run the hook with a payload built from cwd and an optional existing custom title.
hook() {
  jq -c -n --arg cwd "$1" --arg transcript "$TRANSCRIPT" --arg title "${2:-}" \
    '{hook_event_name: "UserPromptSubmit", cwd: $cwd, transcript_path: $transcript, prompt: "hi"}
     + (if $title == "" then {} else {session_title: $title} end)' | "$HOOK"
}

# A git repository with one commit, so that worktrees can be added to it.
make_repo() {
  git init --quiet "$1"
  git -C "$1" -c user.name=t -c user.email=t@example.invalid \
    commit --quiet --allow-empty -m init
}

assert_title() {
  [ "$status" -eq 0 ] || { echo "expected exit 0, got $status: $output" >&2; return 1; }
  [ "${#lines[@]}" -eq 1 ] \
    || { echo "stdout must be exactly one JSON line, got ${#lines[@]}: $output" >&2; return 1; }
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.hookEventName')" = "UserPromptSubmit" ] \
    || { echo "missing hookSpecificOutput.hookEventName: $output" >&2; return 1; }
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.sessionTitle')" = "$1" ] \
    || { echo "expected sessionTitle '$1', got: $output" >&2; return 1; }
}

assert_silent() {
  [ "$status" -eq 0 ] || { echo "expected exit 0, got $status: $output" >&2; return 1; }
  [ -z "$output" ] || { echo "expected no output, got: $output" >&2; return 1; }
}

@test "names a session from its generated title and directory" {
  ai_title "jump-workstation-lock-screen"
  run hook "$PLAIN"
  assert_title "local-it: jump workstation lock screen"
}

@test "lowercases a generated title written as a phrase" {
  ai_title "SwiftBar menu bar crash"
  run hook "$PLAIN"
  assert_title "local-it: swiftbar menu bar crash"
}

@test "leaves a session with a custom title alone" {
  ai_title "jump-workstation-lock-screen"
  run hook "$PLAIN" "local-it: something chosen by hand"
  assert_silent
}

@test "does nothing before a title has been generated" {
  printf '%s\n' '{"type":"user","message":{"content":"mentions \"ai-title\" in passing"}}' \
    >> "$TRANSCRIPT"
  run hook "$PLAIN"
  assert_silent
}

@test "uses the last generated title" {
  ai_title "first-guess"
  printf '%s\n' '{"type":"user","message":{"content":"hello"}}' >> "$TRANSCRIPT"
  ai_title "better-second-guess"
  run hook "$PLAIN"
  assert_title "local-it: better second guess"
}

@test "names a repository root after the repository" {
  make_repo "$TMP/dotfiles"
  ai_title "ssh-keys"
  run hook "$TMP/dotfiles"
  assert_title "dotfiles: ssh keys"
}

@test "names a repository subdirectory after the repository" {
  make_repo "$TMP/dotfiles"
  mkdir -p "$TMP/dotfiles/src/deep"
  ai_title "ssh-keys"
  run hook "$TMP/dotfiles/src/deep"
  assert_title "dotfiles: ssh keys"
}

@test "names a worktree after the main repository" {
  make_repo "$TMP/dotfiles"
  git -C "$TMP/dotfiles" worktree add --quiet -b feature \
    "$TMP/dotfiles/.claude/worktrees/feature-x"
  ai_title "ssh-keys"
  run hook "$TMP/dotfiles/.claude/worktrees/feature-x"
  assert_title "dotfiles: ssh keys"
}

@test "names a worktree outside the repository after the main repository" {
  make_repo "$TMP/dotfiles"
  git -C "$TMP/dotfiles" worktree add --quiet -b feature "$TMP/elsewhere"
  ai_title "ssh-keys"
  run hook "$TMP/elsewhere"
  assert_title "dotfiles: ssh keys"
}

@test "drops a .git suffix from the project name" {
  make_repo "$TMP/justdavis-ansible.git"
  ai_title "dream-router-migration"
  run hook "$TMP/justdavis-ansible.git"
  assert_title "justdavis-ansible: dream router migration"
}

@test "prefers the origin repository name over the directory name" {
  make_repo "$TMP/chezmoi"
  git -C "$TMP/chezmoi" remote add origin https://example.invalid/someone/dotfiles.git
  git -C "$TMP/chezmoi" worktree add --quiet -b feature "$TMP/chezmoi/.claude/worktrees/x"
  ai_title "ssh-keys"
  run hook "$TMP/chezmoi/.claude/worktrees/x"
  assert_title "dotfiles: ssh keys"
}

@test "reads the repository name from an scp-style origin with no path" {
  make_repo "$TMP/checkout"
  git -C "$TMP/checkout" remote add origin git@example.invalid:dotfiles.git
  ai_title "ssh-keys"
  run hook "$TMP/checkout"
  assert_title "dotfiles: ssh keys"
}

@test "reads the repository name from an origin with a trailing slash" {
  make_repo "$TMP/checkout"
  git -C "$TMP/checkout" remote add origin https://example.invalid/someone/dotfiles/
  ai_title "ssh-keys"
  run hook "$TMP/checkout"
  assert_title "dotfiles: ssh keys"
}

@test "malformed input exits 0 with no output" {
  run sh -c "printf 'not json' | '$HOOK'"
  assert_silent
}

@test "empty input exits 0 with no output" {
  run sh -c ": | '$HOOK'"
  assert_silent
}

@test "a missing transcript exits 0 with no output" {
  rm -f "$TRANSCRIPT"
  run hook "$PLAIN"
  assert_silent
}
