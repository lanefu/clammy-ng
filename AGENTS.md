# Repo Notes

## Branches

- `main` is the reference/public implementation branch.
- `home` is the private/home branch with local overlays and private settings.

When making generally reusable changes, prefer keeping them compatible with
`main`. Keep home-only behavior in the home overlay path instead of baking it
into `full.yml`.

## Playbooks

- `full.yml`
  - base/reference router composition
- `home.yml`
  - private entrypoint
  - runs `full.yml`
  - then applies `playbooks/overlays/home.yml`

For work on the home router, prefer:

```bash
source venv/bin/activate
ansible-playbook -b home.yml --limit clammy-ng
```

For targeted work, tags are useful:

```bash
ansible-playbook -b home.yml --limit clammy-ng --tags unbound
ansible-playbook -b home.yml --limit clammy-ng --tags troubleshooting
```

## Home-router Friendnet WireGuard

The standalone `crappy_wg.yml` playbook is not included by `home.yml`.
For the startup-readiness policy and Friendnet-only peer config, use its narrow
tags and limit the run to `clammy-ng`:

```bash
source venv/bin/activate
ansible-playbook -b crappy_wg.yml --limit clammy-ng \
  --tags wireguard-readiness,wireguard-friendnet-config
```

These tags do not render `wg0` or `lanecloud0`. The broader `wireguard` / `wg`
tags render all three tunnel configs. Friendnet startup waits for WAN IPv4 and
DNS resolution of hostname-based peer endpoints; IP-literal endpoints are
skipped by the helper.

## ArmLab BGP Notes

- `host_vars/clammy-ng.yml` is the router source of truth for DNS, firewall,
  and FRR changes.
- Static service names for ArmLab live in `dnsmasq_static_addresses`.
- The ArmLab service VIP block is `172.17.28.0/28`.
- BGP peering from the ArmLab nodes to `clammy-ng` is allowed with the `bgp`
  macro / TCP 179.
- If ArmLab service VIPs stop routing, check:
  - `sudo vtysh -c "show ip bgp summary"`
  - `sudo vtysh -c "show ip route 172.17.28.2/32"`
  - `sudo vtysh -c "show ip route 172.17.28.3/32"`
- If Ansible says BGP is configured but no peers appear, restart FRR and check
  whether the Cilium agents on the cluster have reloaded the BGP feature.

## Router Experiment Development

The disposable router lab is the preferred validation path for router-role
changes before applying `home.yml`. Its source of truth is split deliberately:
`armlab` owns VM/topology lifecycle and this repo owns the isolated router
behavior in `inventory/router-experiment.yml`, `host_vars/test-router-*.yml`,
and `playbooks/router_experiment.yml`.

Run the complete lifecycle from the control wrapper:

```bash
/Users/lane/GIT/EMPIRE/control/empirectl armlab router-lab develop one-router-bgp
/Users/lane/GIT/EMPIRE/control/empirectl armlab router-lab repeat one-router-bgp 3
```

The experiment playbook must remain separate from `home.yml` and `full.yml`.
The repeatability command is intentionally operator-run and should be used
after changes to interfaces, firewall policy, DHCP, FRR, or cloud-init.
For local static validation, run:

```bash
bash tests/router_experiment_smoke.sh
```

## Controller Environment

- Activate the repo-local `venv` before using Ansible.
- This repo uses `ansible.cfg` and a local Ansible home at
  `~/.clammy-ng-ansible`.
- The `lanefu.clammy` collection is a symlinked development checkout:
  `~/.clammy-ng-ansible/collections/ansible_collections/lanefu/clammy`
  ->
  `/Users/lane/GIT/ansible-development/collections/ansible-collection-clammy`

That means collection role behavior may be coming from the live development
checkout, not a static Galaxy install.

## Router Access

- Router hostname: `clammy-ng`
- Inventory address: `192.168.101.1`
- SSH via agent works:

```bash
ssh clammy-ng
```

- Ansible reachability works:

```bash
ansible clammy-ng -m ping
```

Passwordless `sudo` is available for the `lane` user on the router.

## DNS Layout

- `dnsmasq` listens on port `53`
- `dnsmasq` forwards upstream DNS to local `unbound` on `127.0.0.1#8853`
- `dnsmasq_cache_size` is intentionally `0`
  - do not casually enable dnsmasq caching because split-view behavior depends
    on it staying off

Recent tuning on `clammy-ng` and the reference `nanopi-r5s` host vars:

- `serve-expired` enabled in Unbound
- The home router logs RPZ matches for the Multi Light and medium Threat
  Intelligence feeds. The reference host has RPZ query logging disabled.
- explicit Unbound cache sizing added
- extended statistics enabled

## Known Router Quirks

- `fwlogwatch.service` should stay disabled on the home router
  - the helper scripts use `fwlogwatch` ad hoc
  - the daemon itself is not intended to run continuously
- `networking.service` is still a known degraded unit on `clammy-ng`
  - this appears related to legacy `ifupdown` / `chrony` interaction on a
    netplan-based system
- `lanefu.clammy.creature_comforts` has an outstanding Podman-network issue on
  `clammy-ng`
  - `clammy_podman_net` cannot currently be removed by the role logic

## Troubleshooting Helper

Home overlay installs:

```bash
/usr/local/bin/router_health_snapshot.sh
```

Run it on the router during an incident:

```bash
sudo /usr/local/bin/router_health_snapshot.sh
```

It captures:

- Unbound status, stats, and memory
- direct DNS tests through `dnsmasq` and Unbound
- conntrack usage and stats
- softnet counters
- interface counters
- failed units
- recent Unbound logs

## Live Firewall CLI

If Ansible fails, go to the router and inspect the live firewall directly.

```bash
sudo /usr/sbin/foomuuri check
sudo /usr/sbin/foomuuri status
sudo /usr/sbin/foomuuri list
sudo /usr/sbin/foomuuri list macro
sudo /usr/sbin/foomuuri list zone-zone server-dmz
sudo /usr/sbin/foomuuri iplist list
```

Useful commands:

- `check` verifies the config files before loading them.
- `status` shows whether Foomuuri is running and prints the zone/interface map.
- `list` shows the active ruleset.
- `list macro` shows all known macros.
- `list zone-zone <zone-zone...>` is useful when you want to inspect a specific
  policy path.
- `iplist list` shows resolved and tracked IP list entries.

Use this CLI when debugging firewall generation, macro expansion, or a failed
reload that may not be obvious from Ansible output alone.

## Quick Touchpoints

- DNS records and wildcard host mappings:
  - `host_vars/clammy-ng.yml`
  - `dnsmasq_static_addresses`
- DHCP scopes and reservations:
  - `host_vars/clammy-ng.yml`
  - `dnsmasq_dhcp_scopes`
  - `dnsmasq_dhcp_host_reservations`
- Routing and dynamic protocol behavior:
  - `host_vars/clammy-ng.yml`
  - the `frr_*` vars
- Firewall / VLAN policy:
  - `host_vars/clammy-ng.yml`
  - `foomuuri_zone_policy`
  - `foomuuri_nat`
- Base vs home-only router behavior:
  - `full.yml`
  - `home.yml`
  - `playbooks/overlays/home.yml`

## Current Investigation Notes

Intermittent client-visible "network unreachable" reports have not yet been
reproduced on demand.

Current evidence suggests:

- Unbound is not crashing/restarting repeatedly
- DNS latency/availability is a stronger lead than total network failure
- conntrack is not currently near exhaustion
- interface and conntrack counters are worth checking during a live incident
