# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**Important**: Keep this file evergreen.
Avoid adding point-in-time content (current sprint goals, active branches, temporary workarounds)
  that wouldn't make sense if multiple workstreams, PRs, or branches were in progress simultaneously.
Document general principles, workflows, and architecture — not transient project state.

## Overview

This is a dotfiles repository managed by [chezmoi](https://www.chezmoi.io/), a dotfile manager that uses Go templates to handle cross-platform configurations. The repository manages shell configurations, terminal multiplexer settings, editor preferences, and system package installations across macOS and Ubuntu systems.

## Key Commands

### Chezmoi Workflow

Check what would change:
```bash
chezmoi status
chezmoi diff
```

Apply changes to home directory:
```bash
chezmoi apply
```

Edit a managed file (handles templates correctly):
```bash
chezmoi edit <FILE>
```

Add a new file to chezmoi management:
```bash
chezmoi add <FILE>
```

### Important Notes

- **Auto-commit enabled**: Chezmoi is configured to automatically commit and push changes (see `.chezmoi.toml.tmpl`)
- **Template files**: Files ending in `.tmpl` use Go templating. Always use `chezmoi edit` for templated files, never edit them directly in the home directory
- **OS-specific paths**: Nushell config has different paths on macOS vs Linux (see `.chezmoiignore` for OS-specific file application)

## Repository Architecture

### Template System

The repository uses a sophisticated template hierarchy:

1. **Primary templates** (`.chezmoitemplates/`): Shared template content that can be included by multiple files
   - `config.nu` - Main nushell configuration used by both macOS and Linux paths

2. **File templates** (`.tmpl` suffix): Individual files that use Go templating
   - Variables like `.chezmoi.os`, `.chezmoi.osRelease.id` handle OS detection
   - `.isCMS` variable distinguishes personal vs. CMS systems (prompted during init)

3. **OS-specific file handling**: `.chezmoiignore` prevents files from being applied on wrong OS
   - macOS: Uses `~/Library/Application Support/nushell/config.nu`
   - Linux: Uses `~/.config/nushell/config.nu`

### Configuration Files

**Shell Configuration:**
- `dot_bash_profile.tmpl` - Bash login shells: shared PATH/utility setup, sources `~/.bashrc`, then the zellij launcher
- `dot_bashrc.tmpl` - Interactive bash setup (history, completion, aliases, starship); Linux-only niceties gated off macOS
- `dot_zprofile.tmpl` - Zsh login shells: shared PATH/utility setup, then the zellij launcher
- `dot_zshenv` - Sourced for every zsh invocation; minimal (keeps PATH entries unique)
- `dot_zshrc.tmpl` - Interactive zsh setup (history, completion, aliases, starship); no PATH (see shared snippet)
- `dot_bash_aliases` - Bash-specific aliases only (shell-wide ones live in `shell-aliases.sh`)
- `.chezmoitemplates/shell-env.sh` - Canonical PATH/utility/env setup shared by the bash and zsh login files
- `.chezmoitemplates/shell-aliases.sh` - Canonical shell-wide aliases, included by BOTH the login and rc files
- `.chezmoitemplates/zellij-launch.sh` - Interactive zellij `welcome` launcher shared by bash and zsh
- `private_dot_local/bin/executable_zellij-welcome` - Wrapper the launcher execs: runs the
    abandoned-session collector, then opens the chooser
- `.chezmoitemplates/config.nu` - Comprehensive nushell configuration with:
  - PATH management for Homebrew, Cargo, Volta, pipx, and the generic bin dirs (kept in sync with `shell-env.sh`)
  - Starship prompt setup (with lite/full variants based on font support)
  - Helix editor integration
  - Environment-specific setup (CMS vs personal)
- Machine-local overrides (per-host, for tools not installed everywhere; sourced by the shared setup):
  - `dot_config/shell/create_env.local.sh` → `~/.config/shell/env.local.sh` (bash/zsh; e.g. SDKMAN, Docker, GUI apps)
  - `.chezmoitemplates/local.nu` + per-OS `create_local.nu.tmpl` → nushell `local.nu` (same purpose for nu)

**Terminal Multiplexer:**
- `dot_config/zellij/config.kdl.tmpl` - Custom keybindings with vim-style navigation, session serialization enabled, dynamically sets nushell as default shell

**Package Management:**
- `.chezmoidata/system_packages_autoinstall.yaml` - Declarative package manifest for macOS (Homebrew) and Ubuntu (apt + Homebrew)
- `.chezmoiscripts/run_onchange_system_packages_autoinstall.sh.tmpl` - Script that runs when manifest changes, uses `brew bundle` for installation

**Default Apps (macOS):**
- `.chezmoidata/default_apps.yaml` - Which app opens which file extensions on double-click
    (e.g. VS Code rather than Xcode for YAML, Python, C).
    Lists only types to take away from another app; Apple-development types stay with Xcode.
- `.chezmoiscripts/run_onchange_after_macos_default_apps.sh.tmpl` - Applies that list with `utiluti`
    when it changes, and when a listed app that was missing gets installed.
    Since macOS 26.4 the system makes the user confirm each change in a dialog and nothing can
    pre-approve it, so the script sets only the types whose default differs, and an apply with
    nobody at the screen waits on those dialogs.

**Tailscale exit node (macOS):**
- `private_dot_local/bin/executable_tailscale-exit-node-auto` - Turns the Tailscale exit node off on
    the home network and on everywhere else, since Tailscale has no "trusted network" setting.
    "Home" is a physical router whose MAC is listed in the per-machine config; the MAC is read from
    the macOS network store with `scutil`, because `arp` and `ndp` no longer show hardware addresses.
    An unlisted or unknown router counts as away, so it fails toward the exit node.
    The rule is applied once per network connection, not continuously: the last network is kept in
    `~/.local/state/tailscale-exit-node-auto/last-network`, and while it is unchanged an exit node
    turned on or off by hand in Tailscale is left alone.
    Going offline and rejoining the same network counts as a new connection.
    Subcommands: `status` (shows what it sees, changes nothing), `run --force` (apply the rule now),
    `pause`, `resume`.
    Tested by `test/tailscale/`.
- `private_Library/private_LaunchAgents/local.tailscale-exit-node-auto.plist.tmpl` - Runs it on every
    network configuration change, and once a minute as a fallback.
- `.chezmoiscripts/run_onchange_after_tailscale_exit_node_auto.sh.tmpl` - Reloads that LaunchAgent
    when the plist changes.
- `dot_config/tailscale-exit-node-auto/create_config.sh` - Becomes the machine-local
    `~/.config/tailscale-exit-node-auto/config.sh` (created once): the exit node to use and the home
    router MACs, which stay out of the repo.

**Obsidian (macOS):**
- Installed by the `obsidian` cask in the package manifest, which also links the `obsidian` command.
- Opens `.md` files, via its entry in `.chezmoidata/default_apps.yaml`.
- `private_Library/private_Application Support/private_obsidian/modify_obsidian.json` - Turns on the
    "Command line interface" setting (`"cli": true`) that lets the `obsidian` command reach the app.
    It edits only that key in the app-wide `obsidian.json`, passing the rest (the vault list) through
    byte-for-byte; tested by `test/obsidian/`.

### File Placement

The top-level `README.md`'s "Repository Map" section is the source of truth for where things
  live: an annotated `ls`-tree of repo + chezmoi meta, the chezmoi source-state prefix grammar
  (`dot_`, `private_dot_`, `executable_`, `.tmpl`), and a categorized "Apps / Configs Managed"
  list.
See [`.claude/rules/file-placement.md`](./.claude/rules/file-placement.md) for the full rule
  (when to use `.chezmoiscripts/` vs `private_dot_*/` vs the repo root, the cleanup-debt
  convention for feature removals, and when to update the map itself).
For platform/OS differences (when to use `.chezmoiignore` vs template conditionals vs
  per-machine locals, and the empty-parent-dir gotcha), see
  [`.claude/rules/platform-differences.md`](./.claude/rules/platform-differences.md).

### Key Design Patterns

**OS Detection Pattern:**
```go
{{ if eq .chezmoi.os "darwin" -}}
# macOS-specific code
{{ else if eq .chezmoi.osRelease.id "ubuntu" -}}
# Ubuntu-specific code
{{ end -}}
```

**Environment-Specific Configuration:**
The system prompts during `chezmoi init` for `systemType` (personal/cms), which sets `.isCMS` variable used throughout templates for environment-specific settings like:
- CMS: Sets `CTKEY_USERNAME` for AWS CLI token management
- CMS: Configures `NODE_EXTRA_CA_CERTS` for the Zscaler certificate, and `SSL_CERT_FILE`/`REQUESTS_CA_BUNDLE` to Homebrew's keychain-merged CA bundle (for uv, pip, git, curl, Hermes)

**Cross-shell PATH/utility setup:**
One canonical utility list is shared across shells.
Bash and zsh source `.chezmoitemplates/shell-env.sh` from their login files
  (`~/.bash_profile`, `~/.zprofile`), and `.chezmoitemplates/config.nu` mirrors the same list for nushell
  — add a new tool in both places.
PATH lives in the login files (after macOS `path_helper`, which runs in `/etc/zprofile` and `/etc/profile`
  and would otherwise reorder it); the interactive rc files (`~/.bashrc`, `~/.zshrc`) hold no PATH.

**Cross-shell aliases:**
Aliases are a different kind of thing from PATH/env and must NOT go in `shell-env.sh`.
Env vars and PATH are inherited by child processes, so setting them once in the login files covers
  every descendant shell. Aliases are per-shell-instance state and are not inherited.
So `.chezmoitemplates/shell-aliases.sh` is included from BOTH entry points: the login files
  (`~/.bash_profile`, `~/.zprofile`) for non-interactive login shells, which never reach `~/.bashrc`
  (it returns early when non-interactive) or `~/.zshrc` (zsh skips it when non-interactive); and the rc
  files (`~/.bashrc`, `~/.zshrc`) for non-login interactive shells, which never read the login files.
  Redefining an alias is idempotent, so the overlap is harmless.
Pinned versions used by aliases live in `.chezmoidata/tool_versions.yaml` and are shared with the
  nushell equivalents in `.chezmoitemplates/config.nu`, so a version is edited in exactly one place.
The Todoist CLI additionally ships its own Claude Code skill, so bumping `todoist_cli` in that file also
  re-installs the skill via `.chezmoiscripts/run_onchange_todoist_skill.sh.tmpl`, keeping
  `~/.claude/skills/todoist-cli/` (vendor-owned, not chezmoi-managed source) in step with the pin.
Nushell uses `path add` (prepends) vs `++=` (appends); all additions check for directory existence first.
Tools that are NOT in `system_packages_autoinstall.yaml` (i.e. not installed on every system — SDKMAN,
  Docker, GUI apps, etc.) belong in the per-machine local files (`~/.config/shell/env.local.sh` for
  bash/zsh, `local.nu` for nushell), which the shared setup sources — not in the shared snippets.

**Shell startup file order (relevant to where things go):**
- zsh: `~/.zshenv` (always) → *(login)* `~/.zprofile` → *(interactive)* `~/.zshrc` →
    *(login)* `~/.zlogin`.
- bash: login reads `/etc/profile` then `~/.bash_profile`; interactive non-login reads `~/.bashrc`.
- SSH interactive sessions are login shells on both macOS and Linux.
- Non-login interactive shells (e.g. `zsh -i`, or a Linux IDE terminal) don't read the login files, so
    they inherit PATH from their parent process rather than rebuilding it — this is intentional, since
    PATH lives in the login files. A fresh non-login shell with no login ancestor gets only the system
    default PATH; in practice the entry points here (Terminal/iTerm/SSH) are all login shells.

**Auto-launching Zellij:**
Interactive login shells (bash via `~/.bash_profile`, zsh via `~/.zprofile`) exec `zellij -l welcome`
  on any OS via the shared `.chezmoitemplates/zellij-launch.sh`, dropping into the session chooser
  whose panes run nushell.
The exec goes through `~/.local/bin/zellij-welcome` (source:
  `private_dot_local/bin/executable_zellij-welcome`), which the iTerm2 `zellij` profile also runs
  directly, so every route into the chooser shares one entry point.
Both callers probe it first with `zellij-welcome --check` and fall back to plain `zellij -l welcome`,
  because a failed `exec` ends a zsh or macOS bash login shell and would lock out every login.
Safeguards:
- Interactive shells only (`case $- in *i*`) plus a real-tty check (`[ -t 1 ]`), so scripts, `ssh host 'cmd'`,
    scp/rsync, Ansible, cron, launchd, AppleScript, and editor env-resolution probes
    (VS Code/Cursor/Zed/JetBrains/Xcode) are never disturbed.
- IDE integrated terminals skipped by name (`VSCODE_*`, `TERM_PROGRAM`, `ZED_TERM`, `TERMINAL_EMULATOR`).
- The Claude desktop app's shell skipped by name (`TERM_PROGRAM=claude-desktop`).
- `NO_ZELLIJ=1` environment variable opt-out.
    The iTerm2 `zsh` profile is the local route that uses it: a login zsh started with `NO_ZELLIJ=1`.
- Recursion prevention (checks `$ZELLIJ` variable).
- Fallback to the normal shell if zellij missing.

Inbound interactive SSH deliberately gets the chooser too, so a manual `ssh` from inside a local
  Zellij pane nests.
To avoid nesting, use an iTerm2 remote-host profile (which runs no local Zellij), or set `NO_ZELLIJ=1`
  in the remote shell's environment; ssh does not forward it from the local side.

**Abandoned Zellij session GC:**
Before opening the chooser, `zellij-welcome` runs `~/.local/bin/zellij-gc`, which deletes the sessions
  that were abandoned at it.
Its rules, records, and controls are in
  [`private_dot_local/lib/zellij-gc/CLAUDE.md`](./private_dot_local/lib/zellij-gc/CLAUDE.md).

## Development Toolchain

This repository manages configurations for:
- **Shell**: nushell (primary), bash (compatibility)
- **Prompt**: Starship (with nerd font support detection)
- **Terminal Multiplexer**: Zellij (replaces tmux)
- **Editor**: Helix (replaces vim)
- **Node.js**: Volta for version management
- **Python**: uv for build tooling
- **Package Management**: Homebrew (macOS + Ubuntu)

## Claude Code Configuration

This repository also manages Claude Code configuration for consistent setup across workstations.

### Managed Files

**Global Settings:**
- `~/.claude/settings.json` - Global preferences, plugins, and comprehensive pre-approved permissions.
    Generated by `private_dot_claude/modify_settings.json.tmpl`, which owns the whole file
    ("chezmoi wins"): keys the template or the local overlay declare are enforced, anything else
    is stripped, and it compares semantically so Claude Code's key reordering never shows as a diff.
    The one exception is `RUNTIME_KEYS` in that script (e.g. `model`): top-level keys whose value
    is legitimately chosen inside Claude Code per machine and carried through from the live file.
    If `chezmoi status` shows this file as perpetually modified and `chezmoi diff` is only
    reordering plus the removal of a key you did not add, Claude Code has begun persisting
    that key; declare it in the template by default, and see the `RUNTIME_KEYS` comment in the
    script for the narrow case where it belongs there instead.
    Since Claude Code 2.1.119 `/config` choices, and since 2.1.251 `/effort` levels
    (`modelSettings`), are written into this file, so a choice made inside Claude Code shows in
    `chezmoi diff` and is reverted by `chezmoi apply` unless added to the template.
    The template deliberately does not repeat Claude Code's defaults, so upstream default changes
    flow through; only choices that differ from the default are declared.
- `~/.claude/settings.local.json` - Machine-specific overrides (minimal, for truly local settings).
    This is chezmoi's own overlay; Claude Code does not read a user-level `settings.local.json`.
    It is merged into `settings.json` at apply time, and the `merge` function in the script above
    is the canonical statement of the merge rules (in short: objects recurse, lists union, scalars
    replace, and a broken overlay aborts the apply rather than dropping settings).

**Custom Slash Commands:**
- `~/.claude/commands/pr-quality-loop.md` - CI monitoring and fixing loop.
- `~/.claude/commands/pr-merge.md` - Squash merge PR and clean up local branch.

**Custom Skills:**
- `~/.claude/skills/using-zellij/` - How agents here work with Zellij: asking the installed binary's help
    first, driving panes, inspecting sessions, what is destructive, troubleshooting, and upgrading.
- `~/.claude/skills/awaiting-pr-workflows/`, `getting-pr-artifacts/`, `getting-pr-review-comments/`,
    `getting-pr-workflow-results/` - PR workflow helpers used by the slash commands above.

**Plugin Configuration:**
- `~/.claude/plugins/known_marketplaces.json` - Plugin marketplace definitions (Anthropic's official
    plugin and agent-skills marketplaces).

### Configuration Hierarchy

Claude Code settings follow a precedence hierarchy (highest to lowest):
1. **Enterprise Managed** (cannot be overridden)
2. **Command Line Arguments** (temporary session overrides)
3. **Local Project Settings** (`.claude/settings.local.json` in project, git-ignored)
4. **Shared Project Settings** (`.claude/settings.json` in project, version controlled)
5. **User Settings (Global)** (`~/.claude/settings.json` - managed by chezmoi)

### Global vs Project-Specific Configuration

**Global (chezmoi-managed):**
- Comprehensive pre-approved permissions (git, gh, common dev tools, web domains)
- Personal slash commands and skills
- Plugin marketplace configuration
- Applies across all workstations and projects

**Project-Specific (NOT chezmoi-managed):**
- `.claude/` directories in individual project repos
- Project-specific permissions and workflows
- Team-shared configuration (committed to project repos)

### Permission Philosophy

The global `settings.json` includes a comprehensive allow list compiled from all project-specific permissions:
- **Git operations**: add, commit, log, checkout, etc.
- **GitHub CLI**: pr, run, workflow commands
- **Dev tools**: Rust (cargo), Python (uv), Node (npm, bun), data tools (jq, yq, csv)
- **Web domains**: Documentation sites, package registries
- **Skills**: `Skill(...)` rules for the custom slash commands in `~/.claude/commands/`
- **Security**: Deny list for sensitive files (.env, credentials, AWS/SSH keys)

This permissive global setup reduces permission prompts while allowing project-specific overrides.

### Slash Command Usage

Available commands after applying chezmoi configuration:
- `/pr-quality-loop` - Iterative CI check monitoring and fixing until all pass
- `/pr-merge` - Squash merge PR and clean up local branch

Commands support bash command interpolation with `!`backticks`` for dynamic context.

## Testing and Quality

### Mise Task Runner

This repository uses mise for task automation and testing.

**Key tasks:**
- `:lint` - Run shellcheck on managed shell scripts, plus `ruff` and `mypy` on the Python
    mini-projects whose `lint` task the root task calls (configured in each one's `pyproject.toml`)
- `:test` - Run unit tests
- `:ci` - Run complete CI suite (lint + test in parallel)
- `:install-hooks` - Install git pre-commit hooks

**Running tasks:**
```bash
mise run test
mise run ci
```

**Note:** Top-level tasks use simple `:task` syntax. Embedded mini-projects (see below) are mise
  monorepo members with their own `mise.toml`; the root `:test` cascades into them via
  `//<path>:<task>` (e.g. `//private_dot_local/lib/cmd-notify:test`).

### Testing Approach

Two test idioms coexist:
- **bats** (under `test/`) for chezmoi-level black-box tests.
    `test/claude/` drives the Python `modify_settings.json.tmpl` script through stdin, stdout, exit
    status, and its `CLAUDE_SETTINGS_LOCAL` env seam, via the script's own `uv run --script` shebang
    so tests and `chezmoi apply` share one entry point.
    `test/zellij/` runs the `zellij-welcome` wrapper in a throwaway `HOME` against stand-in `zellij`
    and `zellij-gc` executables.
- **pytest** for the embedded Python mini-projects (`private_dot_local/lib/*/tests/`), run as a
    `uv` ephemeral (`uv run --no-project --with pytest`) so no persistent tool or `.venv` is added.
    The root `mise run test` cascades into each via the mise monorepo.

Both follow the same no-mock philosophy: drive the code through `--dry-run` / env seams and assert
  on the would-be side effect (e.g. `cmd-notify`'s would-be notifier invocation), rather than
  mocking. `cmd-notify`'s logic lives in the `cmd_notify` package with the side-effecting I/O (icon
  fetch, notifier dispatch) isolated behind pure functions.

**Pre-commit hooks:** Run `:ci` automatically before each commit (lint + test in parallel).

### Long-Running Command Notifications

`~/.local/bin/cmd-notify` (a thin shim, source: `private_dot_local/bin/executable_cmd-notify`,
  over the `cmd_notify` Python package at `private_dot_local/lib/cmd-notify/`) fires a desktop
  notification when a command in any interactive shell exceeds `CMD_NOTIFY_THRESHOLD` seconds
  (default 60).
Notifications are grouped per command basename so repeats collapse, and an optional icon is
  looked up in `~/.local/share/cmd-notify/icons.txt` (`key=url` format) and lazy-fetched to
  `~/.cache/cmd-notify/icons/`.
Shell hooks live in `.chezmoitemplates/config.nu` (nu), `dot_bashrc.tmpl` (bash), and
  `dot_zshrc.tmpl` (zsh).
Disable with `CMD_NOTIFY_DISABLE=1`.

Claude Code's "needs attention" / "task done" notifications are handled by Claude's native
  settings (`preferredNotifChannel`, `agentPushNotifEnabled`, `inputNeededNotifEnabled` in
  `private_dot_claude/modify_settings.json.tmpl`) — no custom hook scripts.

## Documentation Standards

### Markdown Formatting Guidelines

All markdown files follow standardized formatting rules:
- One sentence per line for better version control.
- 110-character line wrap limit at natural break points.
- Indent wrapped lines 2 spaces past where text begins (count prefix chars + 2):
  - Regular prose: 2 spaces (no prefix, text at column 1, so indent to column 3).
  - List items (`- ` = 2 chars, text at column 3): 4 spaces (indent to column 5).
  - Checklist items (`- [ ] ` = 6 chars, text at column 7): 8 spaces (indent to column 9).
- End all sentence-like lines with periods, including:
  - Regular prose sentences.
  - List items (bullet points and numbered lists).
  - Checklist items (todo entries).
  - Table cells containing full sentences.
  - Code comments in markdown code blocks (follow language conventions).
- Trailing whitespace removal (except when required by Markdown).
- POSIX line endings.
- Consistent formatting across all documentation files.

**Examples of proper formatting:**

Wrapping regular prose (2 spaces):
```
The quick brown fox
  jumped over the lazy dog.
```

Wrapping list items (4 spaces - aligning with text after `- `):
```
- The quick brown fox
    jumped over the lazy dog.
```

Wrapping checklist items (8 spaces - 2 spaces past text start):
```
- [ ] The quick brown fox
        jumped over the lazy dog.
```

Visual guide for checklist indentation:
```
- [ ] Text starts here at column 7
12345678^ (8 spaces - 2 past where text starts)
```

**Examples of lines that should end with periods:**
- ✅ "This is a prose sentence."
- ✅ "- List item describing a feature."
- ✅ "1. Numbered instruction step."
- ✅ "- [ ] Checklist item describing a task."
- ❌ "This sentence is missing punctuation" (missing period)
- ❌ "- List item without proper ending" (missing period)

### Documentation Organization

See `docs/README.md` for documentation structure and naming conventions.
All dated documents use `YYYY-MM-DD-short-name` format with kebab-case.
