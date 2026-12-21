#!/usr/bin/env bash

set -u

wan_interface="${1:-wan}"
downstream_interface="${2:-bond0}"
probe_address="${ROUTER_IPV6_PROBE_ADDRESS:-2606:4700:4700::1111}"

default_route="$(ip -6 route show default dev "$wan_interface" 2>/dev/null | head -n 1)"
wan_addresses="$(ip -6 -o address show dev "$wan_interface" scope global 2>/dev/null || true)"
downstream_addresses="$(ip -6 -o address show dev "$downstream_interface" scope global 2>/dev/null || true)"

if [[ "$default_route" == *"proto ra"* ]]; then
  printf 'WAN RA/default route OK: %s\n' "$default_route"
else
  printf 'WAN RA missing: no IPv6 default route learned on %s\n' "$wan_interface"
fi

if [[ -n "$downstream_addresses" ]]; then
  minimum_lifetime="$(
    awk '
      {
        for (field = 1; field <= NF; field++) {
          if ($field == "valid_lft") {
            value = $(field + 1)
            sub(/sec$/, "", value)
            if (value ~ /^[0-9]+$/ && (minimum == "" || value < minimum)) {
              minimum = value
            }
          }
        }
      }
      END { print minimum }
    ' <<<"$downstream_addresses"
  )"
  if [[ -n "$minimum_lifetime" && "$minimum_lifetime" -lt 600 ]]; then
    printf 'PD expiring: %s has a delegated global prefix with %ss minimum valid lifetime\n' \
      "$downstream_interface" "$minimum_lifetime"
  else
    printf 'PD valid: delegated global address present on %s\n' "$downstream_interface"
  fi
else
  printf 'PD missing: no delegated global address present on %s\n' "$downstream_interface"
fi

printf '\nWAN addresses:\n'
if [[ -n "$wan_addresses" ]]; then
  printf '%s\n' "$wan_addresses"
else
  printf '  link-local only (a WAN IA_NA address is not required for prefix delegation)\n'
fi

printf '\nDownstream addresses:\n'
if [[ -n "$downstream_addresses" ]]; then
  printf '%s\n' "$downstream_addresses"
else
  printf '  no global IPv6 addresses\n'
fi

printf '\nIPv6 forwarding:\n'
sysctl net.ipv6.conf.all.forwarding net.ipv6.conf."$wan_interface".forwarding \
  net.ipv6.conf."$downstream_interface".forwarding 2>/dev/null || true

printf '\nReachability:\n'
if ping -6 -c 1 -W 2 "$probe_address" >/dev/null 2>&1; then
  printf '  OK: %s reachable\n' "$probe_address"
else
  printf '  FAIL: %s not reachable\n' "$probe_address"
fi

printf '\nRecent DHCPv6/RA events:\n'
journalctl -u systemd-networkd --since '30 minutes ago' --no-pager 2>/dev/null |
  grep -Ei 'DHCPv6 client|delegated prefix|DHCP-PD address|router advertisement' |
  tail -n 12 || true
