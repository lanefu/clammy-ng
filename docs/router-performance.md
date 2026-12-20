# Router performance profile

Performance settings belong to the device that was measured. Reusable
Ansible behavior lives in `lanefu.clammy`; hardware-specific values live in
`host_vars/clammy-ng.yml` and are enabled from the home overlay. The public
reference playbook remains unaffected.

## CPU startup policy

`lanefu.clammy.cpu_performance` installs and enables
`cpu-performance.service`, a systemd oneshot unit that applies the selected
governor to each cpufreq policy and then writes that governor's settings.
The role starts the unit during an Ansible run and enables it for boot. The
oneshot returns to inactive on success, so later Ansible runs reapply the
settings. The script checks governor availability and requested sysfs paths
before writing settings.

clammy-ng currently uses `ondemand` with `up_threshold=50`,
`sampling_rate=20000`, `sampling_down_factor=10`, and `io_is_busy=1`. These
values match the existing optimization script and observed runtime state. The
stale `schedutil` value in `/etc/default/cpufrequtils` is not authoritative;
the cpufrequtils service is not installed. Keep this profile host-specific.

## Tuning inventory

| Area | Current evidence | Persistence direction | Open work |
| --- | --- | --- | --- |
| CPU governor curve | `ondemand`; curve values above match the script | Collection oneshot role; clammy-ng values | Role is manually reviewed; coordinate before applying or starting the unit |
| Bond | NetPlan declares bond0 as 802.3ad, fast LACP, 500 ms MII monitor, `layer2` hash; live snapshot reports 2 Gbps | Keep in NetPlan | Existing choice is intentional; no performance-script change needed |
| WAN qdisc and TCP | WAN currently reports `fq_codel`; previous review saw BBR; script sets WAN qdisc and tx queue length | BBR through sysctl; qdisc/queue need a device-aware runtime method | Capture exact live state and assess behavior under bufferbloat and WireGuard tests |
| NIC features and rings | Script disables TSO/GSO/GRO and requests WAN RX/TX rings 1024 | Device-aware startup unit after link discovery | Read back actual values; determine support and rollback per interface |
| NIC coalescing | Script sets 250 usec and later overwrites WAN to 30 usec; prior review observed RX 249/TX 5000 | Device-aware startup unit only after measured target is agreed | Resolve contradictory script and driver limits before encoding |
| IRQ affinity | Script pins IRQs by matching interface text in `/proc/interrupts`; irqbalance was enabled but inactive | Dedicated device-aware startup unit if benchmarks support it | Use stable device/IRQ matching, verify masks after boot, and account for irqbalance startup |
| Firewall flow offload | Existing `/etc/foomuuri/offload.nft` is active; offload rules can bypass later forwarding evaluation | Separate opt-in Foomuuri hook | Bring under Git and validate policy behavior and rollback independently |

These are candidate paths, not a declaration that every script command should
be retained. Benchmark each group against a captured baseline before selecting
its desired values.

## Deployment boundary

Installing or enabling the unit is a configuration deployment and must be
coordinated with the router maintainer. Do not start the unit or reboot the
live router without a planned window and rollback. Until then, repository work
is reviewed without applying it to the router.
