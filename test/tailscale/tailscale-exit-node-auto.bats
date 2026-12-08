#!/usr/bin/env bats
#
# Tests for `tailscale-exit-node-auto`, which turns the Tailscale exit node off on the home
# network and on everywhere else.
#
# Requirements the script must meet (each has at least one test below):
#   1. At home (a physical router whose MAC is listed) with the exit node on, it turns it off.
#   2. Away (a physical router that is not listed) with the exit node off, it turns it on, using
#      the configured EXIT_NODE.
#   3. A router whose MAC is not known counts as away.
#   4. With no config file, every network counts as away.
#   5. MAC addresses compare equal whatever their case, separator, or leading zeros.
#   6. One home router among several physical interfaces is enough to be at home.
#   7. Tunnel interfaces (utun) are ignored: with only those, it is offline.
#   8. It calls `tailscale set` only when the exit node is in the wrong state.
#   9. It changes nothing when offline, when Tailscale is not running, or when paused.
#  10. `status` reports what it would do, and changes nothing, remembered network included.
#  11. `pause` and `resume` stop and restart it; `resume` applies the rule at once.
#  12. Each new network is logged, whether or not it needed a change; a run on an unchanged
#      network logs nothing.
#  13. The rule is applied once per network: on an unchanged network, an exit node turned on or
#      off by hand is left alone.
#  14. A different router, a router MAC that becomes known, a changed home list, and a reconnect
#      to the same network after being offline all count as a new network.
#  15. A network met while Tailscale is not running, or whose `tailscale set` failed, is not
#      remembered: the rule is applied on a later run.
#  16. `run --force` applies the rule on an unchanged network.
#
# No mocks of the script itself: it runs through its own shebang in a throwaway HOME, against
# stand-in `scutil` and `tailscale` executables. `scutil` answers from one file per network
# service; `tailscale` answers `status --json` from a file and records every `set` call.
#
# macOS only: the script reads Tailscale's JSON with `plutil`.
#
# Assertion style: see test/claude/check-mise-usage.bats. Use `[ ]`, never bare `[[ ]]`.

bats_require_minimum_version 1.5.0

HOME_MAC="92:41:b2:00:00:01"
OTHER_MAC="8c:94:1f:00:00:02"

setup() {
  [ "$(uname)" = Darwin ] || skip "macOS only"
  REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"

  export HOME="$BATS_TEST_TMPDIR/home"
  unset XDG_CONFIG_HOME
  CONFIG_DIR="$HOME/.config/tailscale-exit-node-auto"
  LOG="$HOME/Library/Logs/tailscale-exit-node-auto.log"
  mkdir -p "$HOME/.local/bin" "$CONFIG_DIR" "$BATS_TEST_TMPDIR/bin"
  cp "$REPO/private_dot_local/bin/executable_tailscale-exit-node-auto" \
    "$HOME/.local/bin/tailscale-exit-node-auto"
  chmod +x "$HOME/.local/bin/tailscale-exit-node-auto"
  AUTO="$HOME/.local/bin/tailscale-exit-node-auto"

  export FIXTURES="$BATS_TEST_TMPDIR/fixtures"
  export RECORD="$BATS_TEST_TMPDIR/record"
  mkdir -p "$FIXTURES/services" "$RECORD"

  # Stand-in scutil: `list` names one key per file in services/, `show <key>` prints that file.
  cat > "$BATS_TEST_TMPDIR/bin/scutil" <<'EOF'
#!/bin/sh
read -r verb key
case "$verb" in
  list)
    i=0
    for f in "$FIXTURES"/services/*; do
      [ -e "$f" ] || continue
      echo "  subKey [$i] = State:/Network/Service/$(basename "$f")/IPv4"
      i=$((i + 1))
    done
    ;;
  show)
    id=${key#State:/Network/Service/}
    cat "$FIXTURES/services/${id%/IPv4}"
    ;;
esac
EOF

  # Stand-in tailscale: `status --json` prints the fixture (or fails without one); `set` is
  # recorded, one line per call.
  cat > "$BATS_TEST_TMPDIR/bin/tailscale" <<'EOF'
#!/bin/sh
case "$1" in
  status)
    [ -e "$FIXTURES/status.json" ] || exit 1
    cat "$FIXTURES/status.json"
    ;;
  set)
    shift
    echo "$*" >> "$RECORD/set-calls"
    if [ -e "$FIXTURES/set-fails" ]; then
      echo "set failed" >&2
      exit 1
    fi
    ;;
esac
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/scutil" "$BATS_TEST_TMPDIR/bin/tailscale"
  export PATH="$BATS_TEST_TMPDIR/bin:/usr/bin:/bin"

  write_config "$HOME_MAC"
}

# Write the config file with the given home router MACs.
write_config() {
  {
    echo 'EXIT_NODE="test-node"'
    printf 'HOME_GATEWAY_MACS=('
    printf '"%s" ' "$@"
    echo ')'
  } > "$CONFIG_DIR/config.sh"
}

# Add a network service: <id> <interface> <router-ip> [<router-mac>]. The layout copies what
# `scutil` prints on macOS 27, including a nested dictionary that repeats a top-level key.
service() {
  {
    echo '<dictionary> {'
    echo '  Addresses : <array> {'
    echo '    0 : 192.0.2.50'
    echo '  }'
    [ -n "${4:-}" ] && echo "  ARPResolvedHardwareAddress : $4"
    [ -n "${4:-}" ] && echo "  ARPResolvedIPAddress : $3"
    echo '  AdditionalRoutes : <array> {'
    echo '    0 : <dictionary> {'
    echo '      InterfaceName : en99'
    echo '    }'
    echo '  }'
    echo "  InterfaceName : $2"
    echo "  Router : $3"
    echo '}'
  } > "$FIXTURES/services/$1"
}

# Set what Tailscale reports: <backend-state> <on|off>.
tailscale_is() {
  if [ "$2" = on ]; then
    echo "{\"BackendState\": \"$1\", \"ExitNodeStatus\": {\"ID\": \"nABC\", \"Online\": true}}"
  else
    echo "{\"BackendState\": \"$1\"}"
  fi > "$FIXTURES/status.json"
}

# The `tailscale set` calls made so far, one per line.
set_calls() {
  [ -e "$RECORD/set-calls" ] && cat "$RECORD/set-calls"
  return 0
}

@test "at home with the exit node on: turns it off" {
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running on
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=" ]
}

@test "at home with the exit node off: changes nothing" {
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
  grep -q "home: at home, exit node already off; routers: en0 10.0.0.1 $HOME_MAC" "$LOG"
}

@test "away with the exit node off: turns it on, with the configured node" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}

@test "away with the exit node on: changes nothing" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running on
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
  [ "$(wc -l < "$LOG")" -eq 1 ]
  # The same network again: nothing more is logged.
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$LOG")" -eq 1 ]
}

@test "a router whose MAC is unknown counts as away" {
  service A en0 10.0.0.1
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}

@test "without a config file every network is away, and the node is auto:any" {
  rm "$CONFIG_DIR/config.sh"
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=auto:any --exit-node-allow-lan-access=true" ]
}

@test "MACs match whatever their case, separator, or leading zeros" {
  write_config "0A-1B-02-CC-0D-EE"
  service A en0 10.0.0.1 "a:1b:2:cc:d:ee"
  tailscale_is Running on
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=" ]
}

@test "one home router among several interfaces is enough" {
  write_config "aa:aa:aa:aa:aa:aa" "$HOME_MAC"
  service A en0 192.0.2.1 "$OTHER_MAC"
  service B en9 10.0.0.1 "$HOME_MAC"
  tailscale_is Running on
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=" ]
}

@test "tunnel interfaces are ignored: with only those it is offline and changes nothing" {
  service A utun12 100.64.0.1 "$HOME_MAC"
  tailscale_is Running on
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
  run "$AUTO" status
  echo "$output" | grep -q "location:     offline"
}

@test "Tailscale stopped: changes nothing" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Stopped off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
}

@test "Tailscale not reachable at all: changes nothing" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
}

@test "status says what it would do and changes nothing" {
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running on
  run "$AUTO" status
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
  [ ! -e "$LOG" ]
  [ ! -e "$HOME/.local/state/tailscale-exit-node-auto/last-network" ]
  echo "$output" | grep -q "network:      changed since the rule was last applied"
  echo "$output" | grep -q "en0  10.0.0.1  $HOME_MAC"
  echo "$output" | grep -q "location:     home"
  echo "$output" | grep -q "would do:     turn exit node off"
}

@test "pause stops it, and resume applies the rule at once" {
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running on
  run "$AUTO" pause
  [ "$status" -eq 0 ]
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
  run "$AUTO" resume
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=" ]
}

@test "a change is logged, with the routers seen" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$LOG")" -eq 1 ]
  grep -q "away: exit node on (test-node); routers: en0 192.0.2.1 $OTHER_MAC" "$LOG"
}

@test "an unknown subcommand is a usage error" {
  run "$AUTO" bogus
  [ "$status" -eq 64 ]
  [ -z "$(set_calls)" ]
  run "$AUTO" run --bogus
  [ "$status" -eq 64 ]
  [ -z "$(set_calls)" ]
}

@test "away, exit node turned off by hand: left off while the network is unchanged" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running on
  run "$AUTO"
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
  run "$AUTO" status
  echo "$output" | grep -q "network:      unchanged since the rule was last applied"
  echo "$output" | grep -q "would do:     nothing (network unchanged; manual setting left alone)"
}

@test "at home, exit node turned on by hand: left on while the network is unchanged" {
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running off
  run "$AUTO"
  tailscale_is Running on
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ -z "$(set_calls)" ]
}

@test "a different router is a new network: the rule is applied again" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running on
  run "$AUTO"
  tailscale_is Running off
  service A en0 198.51.100.1 "aa:bb:cc:00:00:03"
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}

@test "offline and back on the same network: the rule is applied again" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running on
  run "$AUTO"
  tailscale_is Running off
  rm "$FIXTURES/services/A"
  run "$AUTO"
  [ "$status" -eq 0 ]
  # Offline itself never changes Tailscale.
  [ -z "$(set_calls)" ]
  service A en0 192.0.2.1 "$OTHER_MAC"
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}

@test "a router MAC that becomes known, and is home: the exit node is turned off" {
  service A en0 10.0.0.1
  tailscale_is Running on
  run "$AUTO"
  [ -z "$(set_calls)" ]
  service A en0 10.0.0.1 "$HOME_MAC"
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=" ]
}

@test "adding the router to the home list counts as a new network" {
  write_config "aa:aa:aa:aa:aa:aa"
  service A en0 10.0.0.1 "$HOME_MAC"
  tailscale_is Running on
  run "$AUTO"
  [ -z "$(set_calls)" ]
  write_config "$HOME_MAC"
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=" ]
}

@test "a network met while Tailscale is stopped gets the rule once Tailscale runs" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Stopped off
  run "$AUTO"
  [ -z "$(set_calls)" ]
  tailscale_is Running off
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}

@test "a network met while paused gets the rule on resume" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running off
  run "$AUTO" pause
  run "$AUTO"
  [ -z "$(set_calls)" ]
  run "$AUTO" resume
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}

@test "a failed change is tried again on the next run" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running off
  touch "$FIXTURES/set-fails"
  run "$AUTO"
  [ "$status" -eq 1 ]
  grep -q "FAILED: set failed" "$LOG"
  rm "$FIXTURES/set-fails"
  run "$AUTO"
  [ "$status" -eq 0 ]
  [ "$(set_calls | wc -l)" -eq 2 ]
}

@test "run --force applies the rule on an unchanged network" {
  service A en0 192.0.2.1 "$OTHER_MAC"
  tailscale_is Running on
  run "$AUTO"
  tailscale_is Running off
  run "$AUTO"
  [ -z "$(set_calls)" ]
  run "$AUTO" run --force
  [ "$status" -eq 0 ]
  [ "$(set_calls)" = "--exit-node=test-node --exit-node-allow-lan-access=true" ]
}
