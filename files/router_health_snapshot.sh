#!/usr/bin/env bash

set -u

section() {
  printf '\n== %s ==\n' "$1"
}

show_cmd() {
  local label="$1"
  shift
  section "$label"
  "$@" 2>&1 || true
}

snapshot_time="$(date -u '+%Y-%m-%d %H:%M:%S UTC')"

printf 'router_health_snapshot %s\n' "$snapshot_time"

show_cmd "host" hostnamectl --static
show_cmd "uptime" uptime
show_cmd "loadavg" cat /proc/loadavg
show_cmd "memory" free -h
show_cmd "disk" df -h /

show_cmd "unbound status" unbound-control status
show_cmd "unbound stats" sh -c \
  "unbound-control stats_noreset | egrep 'total.num.queries=|total.num.queries_timed_out=|total.requestlist.avg=|total.recursion.time.avg=|total.num.cachehits=|total.num.cachemiss='"
show_cmd "unbound process" sh -c \
  "pid=\$(pidof unbound 2>/dev/null) && ps -o pid,%mem,rss,vsz,etime,cmd -p \"\$pid\""

show_cmd "dns path via dnsmasq" sh -c \
  "dig +time=2 +tries=1 @127.0.0.1 -p 53 openai.com A | sed -n '1,24p'"
show_cmd "dns path via unbound" sh -c \
  "dig +time=2 +tries=1 @127.0.0.1 -p 8853 openai.com A | sed -n '1,24p'"

show_cmd "wan networkd status" networkctl status wan --no-pager
show_cmd "bond0 networkd status" networkctl status bond0 --no-pager
show_cmd "ipv6 summary" /usr/local/bin/router_ipv6_status.sh
show_cmd "ipv6 routes" sh -c \
  "ip -6 addr show dev bond0; printf '\\n'; ip -6 route show; printf '\\n'; ip -6 route get 2607:f8b0:4004:c17::8a"

show_cmd "conntrack sysctls" sh -c \
  "sysctl net.netfilter.nf_conntrack_count net.netfilter.nf_conntrack_max net.netfilter.nf_conntrack_buckets 2>/dev/null"
show_cmd "softnet stat" sh -c \
  "awk '{print NR \":\" \$1 \" \" \$2 \" \" \$3}' /proc/net/softnet_stat | head -n 8"

section "interface counters"
for iface in wan bond0 lan1 lan2; do
  printf '\n-- %s --\n' "$iface"
  ip -s link show dev "$iface" 2>&1 || true
done

if command -v conntrack >/dev/null 2>&1; then
  show_cmd "conntrack stats" conntrack -S
else
  section "conntrack stats"
  printf 'conntrack tool not installed\n'
fi

show_cmd "failed units" systemctl --failed --no-pager
show_cmd "recent unbound log" sh -c \
  "journalctl -u unbound --since '30 minutes ago' --no-pager | tail -n 80"
