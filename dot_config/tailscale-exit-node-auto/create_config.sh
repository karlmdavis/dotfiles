##
# ~/.config/tailscale-exit-node-auto/config.sh — machine-LOCAL settings for tailscale-exit-node-auto.
#
# Created once by chezmoi (never overwritten); edit freely per machine. Sourced by
# ~/.local/bin/tailscale-exit-node-auto as bash.
##

# The exit node to use when away from home: a Tailscale IP, a machine name, or "auto:any" to let
# Tailscale pick.
EXIT_NODE="auto:any"

# MAC addresses of the home network's router(s). On a network whose router is one of these, the
# exit node is turned off; everywhere else it is turned on. While this is empty, every network
# counts as "away".
#
# To find the value: run `tailscale-exit-node-auto status` at home and copy the MAC under
# "routers seen", once on Wi-Fi and once wired in case they differ.
HOME_GATEWAY_MACS=()
