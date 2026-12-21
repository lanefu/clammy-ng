# clammy-ng

The next generation ansible-managed linux router framework using all the trendy
new things

## preface

If you dislike systemd. This project is not for you.

## intro

Current device target is a nanopi-r5s running Armbian using a WAN port for
internet, and then LAN1 and LAN2 aggregated in a
[Router on a stick](https://en.wikipedia.org/wiki/Router_on_a_stick) pattern for
east-west traffic.

This should work on a standard ARM or x86 debian linux system. Currently
targeted at Debian Trixie. Foomuuri is not in the bookworm repo, it would be
easy to modify the foomuuri role to install from source, but hasn't been done.

Desire is to have a robust router config with zone firewall leveraging the
following underlying components:

- netplan
- [foomuuri](https://github.com/FoobarOy/foomuuri)
- dnsmasq
- unbound
- chrony
- frrouting
- wireguard

## current capabilities

- wan configuration
- bonding/LACP config
- vlan support
- dynamic routing via frrouting
- dhcp zones
- dns
- dns filtering using unbound rpz files
- ntp server with chrony
- zone firewall policies
- dynamic dns client setup
- helper script for leases
  - clammy_leases.sh
- helper script for report logs
  - firewall_report_wan_sample.sh
- helper script for rustnet-monitor
  - rustnet_wrapper.sh
- armbian adjustments
  - irqbalance
  - schedutil governor
- install some helpful tools
  - mtr
  - bmon
  - vnstat
  - lnav
  - dig
  - batcat
  - gping
  - btop
- podman support for easy off-the-shelf add-ons

## getting started

This repo is meant to be the ansible project directory--or close to it plus
documentation.. Trying to leverage off-the-shelf roles when possible. Other
roles will via the
[clammy collection](https://github.com/lanefu/ansible-collection-clammy) The
roles in the clammy collection need README.md updates, but the defaults/main.yml
are very understandable. code should be straight forward

### environment setup

There are better ways, but this way for now... `.gitignore` has been
preconfigured to use a namedspace ansible home `~/.clammy-ng-ansible/` and
`venv` used in the example.

#### requirements

assume you have python3 and python3-venv installed

```
python3 -m venv venv
source venv/bin/activate
python3 -m pip install -r requirements.txt
ansible-galaxy install -r requirements.yml
ansible-galaxy install -r requirements-clammy-ng.yml
```

## approach notes

- everything should be ansible role driven
- components should be a le carte so users can choose what they need.
- only roles in calling playbook ex: full.yml
- all config driven by host_vars or group_vars
- consider an optional `networkd-dispatcher` capability for managed, event-driven
  network hooks; define its handler lifecycle and state semantics before using
  it for service readiness such as DHCPv6 prefix delegation

### tool selection

- try to use modern linux tools
- no large daemons
- friendly tui for looking at state on router
- use things like node_exporter and dnsmasq_exporter for visualizing externally

## Examples

- See the [full.yml playboook](full.yml) for a default playbook that applies all
  roles.
- See the [nanopi-r5s host var](host_vars/nanopi-r5s.yml) for configuration
  example of all functionality.
- Home-router USB GPS and Chrony constraints and operating checks are in
  [`docs/chrony-gps.md`](docs/chrony-gps.md).

## Router experiments

Use the lab-only router boundary when working with test routers:

- playbook: [`playbooks/router_experiment.yml`](playbooks/router_experiment.yml)
- inventory: [`inventory/router-experiment.yml`](inventory/router-experiment.yml)
- behavior source of truth: [`host_vars/test-router-1.yml`](host_vars/test-router-1.yml)
- second experimental router behavior: [`host_vars/test-router-2.yml`](host_vars/test-router-2.yml)

This path is intentionally separate from `home.yml` so the production router
composition stays unchanged while the lab router stack evolves independently.

The experiment follows the live `lane` NetBox tenant and the same BGP ASN
convention as the home router stack:

- `192.168.100.0/24` on VLAN 1000 for the transit link
- `192.168.101.0/24` on VLAN 1001 for the first router LAN
- `192.168.102.0/24` on VLAN 1002 for the second router LAN
- router side ASN: `64512`
- armlab side ASN: `64513`

## Quirks

### netplan

Calling the netplan role twice is a little awkward since it really targets all
netplan yaml files on netplan execution. It was more hygienic to have separate
files files for the interfaces. This could be improved.

### Debian

I've been developing this against an Armbian build of Debian Trixie, and the
process has been quite smooth. I've been utilizing the rolling release for over
18 months, even when Trixie was still in the sid branch. This should function
correctly with a standard Debian Trixie installation as well. While Foomuuri
isn't directly available in the Debian Bookworm repositories, the role could be
easily adapted to install it from source. However, my primary target for this
project is Debian Trixie.

## demo and screenshots

Updating firewall demo with ansible / clammy-ng

![firewalldemo](docs/assets/screenshots/firewall_demo01.gif)

Clean interface names thanks to netplan

![](docs/assets/screenshots/interface_names.png)

Handy Script to view dhcp leases

![](docs/assets/screenshots/clammy_leases.png)

Filter live firewall logs easily with lnav

![](docs/assets/screenshots/firewall_logs_lnav.png)

Bandwidth Monitoring with bmon

![](docs/assets/screenshots/bmon.png)
