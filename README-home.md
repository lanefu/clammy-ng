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

Use `empirectl router ipv6-status` for a concise WAN default-route RA,
delegated-prefix, forwarding, and reachability summary. Its RA line confirms
the upstream default route only; it does not verify that clients receive
downstream advertisements. A link-local IPv6 gateway learned from the Verizon
router advertisement is expected.

Operational lessons learned:

- `IA_NA` may come back with `NoAddrsAvail` even when prefix delegation is healthy.
- Foomuuri's built-in `dhcp-client` macro is IPv4-only. FiOS DHCPv6 replies
  are unicast to UDP 546 on the router's WAN link-local address, so the
  WAN-to-localhost policy must also allow the custom `dhcpv6-client` macro.
- The observed FiOS lease uses T1 3600 seconds, T2 5760 seconds, and a
  7200-second preferred/valid lifetime.
- `traceroute6` can show only `*` hops even when the router is forwarding IPv6 correctly, so treat that as a hint, not proof of failure.
- confirm health with `networkctl status wan`, `ip -6 route show`, and a packet capture on `wan` before assuming the firewall is blocking traffic.

### Downstream RA startup recovery (2026-12-20)

After the router moved from kernel `6.18.66` to `6.18.69`, systemd-networkd
`257.13-1~deb13u1` received the Verizon `/56`, assigned the delegated `/64` to
`bond0`, and retained IPv6 reachability from the router. The Mac and phone on
the `bond0` user network had only link-local IPv6 and no usable downstream
default route. A packet capture saw the phone's Router Solicitations arrive on
`bond0`, but no Router Advertisement reply.

The `50-verizon-dhcpv6-pd.conf` drop-in was present and loaded with
`IPv6SendRA=yes` and `Announce=yes`. Live Foomuuri rules accepted router
solicitations on input and link-local router advertisements on output. The
flowtable rules only handle forwarded TCP/UDP and were unrelated. The IPv6
configuration is committed in `host_vars/clammy-ng.yml`; no current
uncommitted change was found.

Running the targeted command below caused networkd to emit RAs immediately on
`bond0`. The RAs advertised `2600:4040:10b2:2901::/64`; the Mac then formed
SLAAC addresses, installed the router's link-local default route, and passed
an external IPv6 ping. The phone also began address discovery and its IPv6
connectivity test passed. No Foomuuri reload or reboot was needed.

```bash
sudo networkctl reconfigure bond0
```

Treat this as the proven recovery if the symptom recurs. Do not substitute a
Foomuuri reload: the firewall path is already permitting RS/RA. A similar open
systemd report describes an 802.3ad bond not processing incoming RAs until
reconfiguration, but that is not the same direction of failure and does not
prove the cause here: https://github.com/systemd/systemd/issues/19627.

No boot-time automation is installed. `networkd-dispatcher` is absent, and a
generic `network-online.target` or `routable` trigger could run before DHCPv6
prefix delegation finishes. If this repeats after a future reboot, capture RS
and RA on `bond0`, record networkd logs and PD timing, then decide whether a
one-shot trigger tied to the delegated address can be made reliable.

DNS resolution was healthy during this incident: dnsmasq and Unbound both
returned AAAA records, and dnsmasq answered a direct query to the router's
global IPv6 address. Unbound listens on IPv4 loopback and dnsmasq forwards to
it. The captured RA carried the delegated prefix but no RDNSS option; client
DNS ordering warnings are separate from IPv6 forwarding and AAAA lookups.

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
