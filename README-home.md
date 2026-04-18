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

## usage

Use the private overlay entrypoint when working on the home branch:

```bash
source venv/bin/activate
ansible-playbook home.yml --limit clammy-ng
```

Use `full.yml` when you want to validate the base/reference behavior without
private overlays.
