# clammy-ng home overlay

This repo can be used in two layers:

- `full.yml` is the reference router playbook. Keep this close to the public
  implementation so it stays reusable and easy to compare upstream.
- `home.yml` is the private entrypoint for home-specific overlays that should
  not live in the reference playbook.

## layout

- `full.yml`
  - base router composition
- `home.yml`
  - runs `full.yml`
  - then applies home-only overlay playbooks
- `playbooks/overlays/home.yml`
  - place small private tasks here, like disabling services that are installed
    for ad hoc CLI use but should not run as daemons

## current home overlay behavior

Currently the home overlay disables any units listed in
`utility_services_disabled`.

Example in `host_vars/clammy-ng.yml`:

```yaml
utility_services_disabled:
  - fwlogwatch.service
```

That keeps `fwlogwatch` installed for helper scripts like
`firewall_report_wan_sample.sh`, while preventing the service from starting at
boot.

The home overlay also installs a troubleshooting helper on the router:

- `/usr/local/bin/router_health_snapshot.sh`

That script captures a quick point-in-time snapshot of:

- unbound status and core stats
- local DNS lookups through `dnsmasq` and direct `unbound`
- conntrack sysctls
- softnet backlog counters
- interface counters
- failed units
- recent unbound logs

## IPv6 on Verizon FiOS

The working WAN recipe on this line is:

- enable IPv6 DHCP on `wan`
- accept router advertisements on `wan`
- request DHCPv6 prefix delegation with a `/56` hint
- assign delegated subnet ID `1` to `bond0` and advertise that `/64` with SLAAC

Use `empirectl router ipv6-status` for a concise RA, delegated-prefix,
forwarding, and reachability summary. A link-local IPv6 gateway learned from
the Verizon router advertisement is expected.

Operational lessons learned:

- `IA_NA` may come back with `NoAddrsAvail` even when prefix delegation is healthy.
- Foomuuri's built-in `dhcp-client` macro is IPv4-only. FiOS DHCPv6 replies
  are unicast to UDP 546 on the router's WAN link-local address, so the
  WAN-to-localhost policy must also allow the custom `dhcpv6-client` macro.
- The observed FiOS lease uses T1 3600 seconds, T2 5760 seconds, and a
  7200-second preferred/valid lifetime.
- `traceroute6` can show only `*` hops even when the router is forwarding IPv6 correctly, so treat that as a hint, not proof of failure.
- confirm health with `networkctl status wan`, `ip -6 route show`, and a packet capture on `wan` before assuming the firewall is blocking traffic.

### IPv6 plumbing

There are two independent conversations on `wan`:

1. Verizon sends an IPv6 Router Advertisement. It gives the router a
   link-local next hop such as `fe80::8aa2:5eff:fe12:a7ca` and installs the
   IPv6 default route. The router does not need a public IPv6 address on
   `wan`.
2. The router uses DHCPv6 to request a delegated prefix. The successful
   exchange is Solicit, Advertise, Request, Reply. Verizon delegates a dynamic
   `/56`; this is separate from an IA_NA address request.

`systemd-networkd` then consumes subnet ID `1` from that `/56`, assigns the
resulting `/64` to `bond0`, enables forwarding, and sends Router
Advertisements on `bond0`. Clients use SLAAC to construct their own addresses
and learn that the router is their default gateway.

```text
Verizon router
  |  RA: link-local default gateway
  |  DHCPv6-PD: dynamic /56
  v
wan on clammy-ng
  |  systemd-networkd selects subnet ID 1
  v
bond0: delegated /64
  |  Router Advertisements + SLAAC
  v
user clients
```

The clocks are also independent:

- The upstream RA route has its own router lifetime, normally near 1800
  seconds, and should be refreshed by later RAs.
- The observed DHCPv6-PD lease has T1 3600 seconds, T2 5760 seconds, and a
  7200-second valid lifetime.
- The `/64` address and client advertisements follow the delegated-prefix
  lifetime, not the upstream RA route's displayed expiry.

### Seeing each layer

Start with the summary:

```bash
empirectl router ipv6-status
```

Inspect the upstream RA and link-local gateway:

```bash
empirectl ssh router 'networkctl status wan --no-pager'
empirectl ssh router 'ip -6 route show default dev wan'
```

Inspect the delegated prefix and downstream `/64`:

```bash
empirectl ssh router 'networkctl status bond0 --no-pager'
empirectl ssh router 'ip -6 address show dev bond0 scope global'
empirectl ssh router 'journalctl -u systemd-networkd --boot --no-pager | grep -E "delegated prefix|DHCP-PD address"'
```

Inspect the firewall path for DHCPv6 replies:

```bash
empirectl ssh router 'sudo nft list chain inet foomuuri wan-localhost_6'
```

That chain must accept UDP destination port 546. Packet capture can prove each
DHCPv6 message independently of networkd and the firewall:

```bash
empirectl ssh router 'sudo tcpdump -ni wan -vvv "icmp6 or udp port 546 or udp port 547"'
```

Inspect router-side forwarding and reachability:

```bash
empirectl ssh router 'sysctl net.ipv6.conf.all.forwarding'
empirectl ssh router 'ip -6 route get 2606:4700:4700::1111'
empirectl ssh router 'ping -6 -c 3 2606:4700:4700::1111'
```

On a user client, verify three separate facts:

```bash
ip -6 address show
ip -6 route show default
curl -6 https://cloudflare.com/cdn-cgi/trace
```

The client should have a global address from the `bond0` `/64`, a default
route through the router's link-local address, and successful outbound IPv6.

## usage

Use the private overlay entrypoint when working on the home branch:

```bash
source venv/bin/activate
ansible-playbook home.yml --limit clammy-ng
```

Use `full.yml` when you want to validate the base/reference behavior without
private overlays.
