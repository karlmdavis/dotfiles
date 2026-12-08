# config.nu
#
# Installed by:
# version = "0.106.1"
#
# This file is used to override default Nushell settings, define
# (or import) custom commands, or run any other startup tasks.
# See https://www.nushell.sh/book/configuration.html
#
# Nushell sets "sensible defaults" for most configuration settings, 
# so your `config.nu` only needs to override these defaults if desired.
#
# You can open the chezmoi-rendered version of this file in your default editor using:
#     config nu
#
# To edit the source chezmoi template, run:
#     chezmoi edit $nu.config-path
#
# You can also pretty-print and page through the documentation for configuration
# options using:
#     config nu --doc | nu-highlight | less -R


##
# Environment Variables and Path Additions
#
# Note: `++=` appends entries, while `path add` prepends entries.
##
use std/util 'path add'

{{- if .isCMS }}
# Trust the corporate (Zscaler) root CA for Node TLS (only when the cert is present).
let zscaler_cert = ($nu.home-dir | path join "ZscalerRootCertificate-2048-SHA256.crt")
if ($zscaler_cert | path exists) { $env.NODE_EXTRA_CA_CERTS = $zscaler_cert }
# Point OpenSSL/rustls/requests-based tools (uv, pip, git, curl, Hermes' child processes) at a
# complete CA bundle: Homebrew's ca-certificates merges keychain roots (incl. Zscaler) into Mozilla's.
let brew_ca_bundle = "/opt/homebrew/etc/ca-certificates/cert.pem"
if ($brew_ca_bundle | path exists) {
  $env.SSL_CERT_FILE = $brew_ca_bundle
  $env.REQUESTS_CA_BUNDLE = $brew_ca_bundle
}
{{- end }}

# Personal scripts kept under version control or as scratch tooling.
path add ($nu.home-dir | path join 'bin')

# Add /usr/local/bin to my path.
path add '/usr/local/bin'

# Configure Homebrew.
{{ if eq .chezmoi.os "darwin" -}}
let homebrew_prefix = '/opt/homebrew'
{{ else if eq .chezmoi.osRelease.id "ubuntu" -}}
let homebrew_prefix = '/home/linuxbrew/.linuxbrew'
{{ end -}}
if ($homebrew_prefix | path exists) {
    $env.HOMEBREW_PREFIX = $homebrew_prefix
    $env.HOMEBREW_CELLAR = ($env.HOMEBREW_PREFIX | path join 'Cellar')
    $env.HOMEBREW_REPOSITORY = $env.HOMEBREW_PREFIX
    path add ($env.HOMEBREW_PREFIX | path join 'bin')
    path add ($env.HOMEBREW_PREFIX | path join 'sbin')
    let man_dir = ($env.HOMEBREW_PREFIX | path join 'share' | path join 'man')
    $env.MANPATH = if "MANPATH" in $env {
        $env.MANPATH
        | split row ":"
        | prepend $man_dir
        | str join ":"
    } else {
        $"($man_dir):"
    }
    let info_dir = ($env.HOMEBREW_PREFIX | path join 'share' | path join 'info')
    $env.INFOPATH = if "INFOPATH" in $env {
        $env.INFOPATH
        | split row ":"
        | prepend $info_dir
        | str join ":"
    } else {
        $"($info_dir):"
    }
}

# Add Rust toolchain to my path.
$env.CARGO_HOME = ($nu.home-dir | path join '.cargo')
path add ($env.CARGO_HOME | path join "bin")

# Configure Volta.
$env.VOLTA_HOME = ($nu.home-dir | path join '.volta')
path add ($env.VOLTA_HOME | path join 'bin')

# Configure pipx.
path add ($nu.home-dir | path join '.local' | path join 'bin')

# Source machine-local PATH/env (tools not installed on every system — e.g. SDKMAN, Docker, GUI apps).
# Edit local.nu in this config dir (created once by chezmoi, never overwritten); `path add` is available.
#
# NOTE: nushell resolves `source` at parse time, so local.nu MUST exist or nushell will fail to start
# (wrapping this in `if (path exists)` does NOT help — the path is parsed regardless of the branch).
# chezmoi creates it as a create_ stub; if it ever goes missing, run `chezmoi apply` to recreate it.
source local.nu


##
# Aliases.
##

# `td` — Todoist CLI via pinned npx fetch (no global install).
# Version pinned in .chezmoidata/tool_versions.yaml, shared with the bash/zsh alias in
# .chezmoitemplates/shell-aliases.sh.
alias td = npx --package={{ .tools.todoist_cli }} -- td

# `chezmoi-ddiff` — `chezmoi diff` rendered by difftastic (see dot_config/chezmoi/chezmoi-ddiff.toml.tmpl).
alias chezmoi-ddiff = chezmoi diff --config ~/.config/chezmoi/chezmoi-ddiff.toml

{{ if eq .chezmoi.os "darwin" -}}
##
# KeePassXC: `kp <command> [args]`.
#
# Runs keepassxc-cli against $env.KP_DATABASE, unlocked with the master password stored in the macOS
# Keychain item named $env.KP_KEYCHAIN_SERVICE (account: $USER). Create that item with an empty
# trusted-app list so macOS confirms every unlock (click "Allow", never "Always Allow"):
#     security add-generic-password -a $env.USER -s <service> -l <label> -T "" -w
# The password streams from `security` straight into keepassxc-cli's stdin: it never lands in a
# variable, an argument list, or shell history. Override either setting in local.nu.
#
# Examples:
#     kp ls                    kp search docker         kp show "CMS EUA Login"
#     kp clip "CMS EUA Login"  kp totp "CMS EUA Login"  kp generate -L 24
#
# `kp totp <entry>` is shorthand for `show --totp`. `generate` / `diceware` / `estimate` skip the
# unlock. Commands that read stdin (`add -p`, `edit -p`, `open`) can't work through `kp`, since
# stdin carries the master password: use `--generate`, or run keepassxc-cli directly.
##
{{- if .isCMS }}
$env.KP_DATABASE = ($env.KP_DATABASE? | default ($nu.home-dir | path join 'cms-passwords.kdbx'))
$env.KP_KEYCHAIN_SERVICE = ($env.KP_KEYCHAIN_SERVICE? | default 'keepassxc-cms')
{{- end }}
# (An if/else chain, not early `return`s: `return` after an external drops its output from the pipeline.)
def --wrapped kp [command?: string, ...args] {
    if $command == null or $command in ['help' '-h' '--help'] {
        ^keepassxc-cli --help
    } else if $command in ['generate' 'diceware' 'estimate'] {
        ^keepassxc-cli $command ...$args
    } else {
        let database = $env.KP_DATABASE? | default ''
        let service = $env.KP_KEYCHAIN_SERVICE? | default ''
        if ($database | is-empty) or ($service | is-empty) {
            error make { msg: 'kp: set $env.KP_DATABASE and $env.KP_KEYCHAIN_SERVICE (e.g. in local.nu)' }
        }
        let cli_command = if $command == 'totp' { 'show' } else { $command }
        let cli_flags = if $command == 'totp' { ['--totp'] } else { [] }
        ^security find-generic-password -a $env.USER -s $service -w
        | ^keepassxc-cli $cli_command --quiet ...$cli_flags $database ...$args
    }
}
{{- end }}


##
# Other Configuration
#
# Note: Some of this requires the above path, etc. setup, so this needs to be after it.
##

# Disable nu's default startup banner.
$env.config.show_banner = false

# Save shell command history more or less permanently.
$env.config.history.max_size = 5_000_000_000
$env.config.history.sync_on_enter = true
$env.config.history.file_format = 'sqlite'
$env.config.history.isolation = true

# Enable the [Starship](https://starship.rs) prompt (lite vs full).
mkdir ($nu.data-dir | path join "vendor/autoload")

# Linux console sessions (e.g. Ubuntu Server with a physical monitor) do not support fancy fonts.
# Decide which starship config to use: lite for TERM=linux or when NO_NERD_FONT set.
let starship_config_full = ($nu.home-dir | path join ".config" | path join "starship.toml")
let starship_config_lite = ($nu.home-dir | path join ".config" | path join "starship-lite.toml")
if ( ("TERM" in $env) and ($env.TERM == 'linux') ) or ("NO_NERD_FONT" in $env) {
    if ($starship_config_lite | path exists) {
        $env.STARSHIP_CONFIG = $starship_config_lite
    }
} else if ($starship_config_full | path exists) {
    $env.STARSHIP_CONFIG = $starship_config_full
}

if (which starship | is-not-empty) {
    # starship's init sets PROMPT_MULTILINE_INDICATOR to a pre-rendered ANSI string, and nushell
    # exports every string env var to external commands. Some can't carry control characters:
    # Hermes copies its whole env into a launchd plist, which rejects them, so its gateway (and
    # `hermes desktop`) failed to start. A closure renders the same indicator but is never
    # exported, so it's appended to run right after starship's own init.
    [
        (starship init nu)
        "\n# Appended by config.nu: keep the ANSI indicator out of external commands' env.\n$env.PROMPT_MULTILINE_INDICATOR = {|| ^starship prompt --continuation }\n"
    ] | str join | save -f ($nu.data-dir | path join "vendor/autoload/starship.nu")
}

# mise — tool version manager. Generates a nushell module that rewrites PATH on each `cd` based on the
# nearest mise.toml / .tool-versions. Reuses the vendor/autoload mechanism set up above for starship.
# No-op when mise isn't installed (mise is in the package manifest, so on a freshly-applied system
# it will be present).
if (which mise | is-not-empty) {
    mise activate nu | save -f ($nu.data-dir | path join "vendor/autoload/mise.nu")
}

# Set helix as default editor (EDITOR + VISUAL, matching bash/zsh).
let helix_bin = ($homebrew_prefix | path join 'bin' | path join 'hx')
if ($helix_bin | path exists) {
    $env.config.buffer_editor = $helix_bin
    $env.EDITOR = $helix_bin
    $env.VISUAL = $helix_bin
}

# Make the `dirs` command available.
use std/dirs


##
# Long-running command notifications.
#
# Captures command + start time in pre_execution, invokes cmd-notify in pre_prompt so the
# duration / exit code / cwd are known. Helper is a no-op when missing or when
# CMD_NOTIFY_DISABLE=1.
##

const cmd_notify = '{{ .chezmoi.homeDir }}/.local/bin/cmd-notify'
if ($cmd_notify | path exists) {
    $env.config.hooks.pre_execution = ($env.config.hooks.pre_execution ++ [{||
        $env.__CMD_NOTIFY_START = (date now | format date '%s')
        $env.__CMD_NOTIFY_CMD = (commandline)
    }])
    $env.config.hooks.pre_prompt = ($env.config.hooks.pre_prompt ++ [{||
        if '__CMD_NOTIFY_START' in $env {
            let duration = ((date now | format date '%s') | into int) - ($env.__CMD_NOTIFY_START | into int)
            ^$cmd_notify $env.__CMD_NOTIFY_CMD $duration $env.LAST_EXIT_CODE (pwd)
            hide-env __CMD_NOTIFY_START
            hide-env __CMD_NOTIFY_CMD
        }
    }])
}
