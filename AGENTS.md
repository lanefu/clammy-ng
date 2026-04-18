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
- RPZ query logging disabled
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

## Current Investigation Notes

Intermittent client-visible "network unreachable" reports have not yet been
reproduced on demand.

Current evidence suggests:

- Unbound is not crashing/restarting repeatedly
- DNS latency/availability is a stronger lead than total network failure
- conntrack is not currently near exhaustion
- interface and conntrack counters are worth checking during a live incident
