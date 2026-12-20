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

The live values below were read from clammy-ng on 2026-12-20 after the CPU
policy apply. They are the current measured baseline, not proposed replacements.

| Device/scope | Live baseline | Evidence and implication |
| --- | --- | --- |
| WAN `wan` | `st_gmac`; 8 Tx/Rx queues; TSO/GSO/GRO off; RX/TX rings 1024/1024; RX/TX coalescing 249/5000 usec; `fq_codel`; txqueuelen 1000; IRQs 81/82 pinned to CPU3 | Rings are at driver maximum. Script's 250 usec then 30 usec writes do not match the current TX value; determine supported behavior before changing. |
| LAN member `lan1` | PCI `0000:01:00.0`; 1 Tx/Rx queue; TSO/GSO/GRO off; RX/TX rings 256/256; `pfifo_fast`; IRQ 86 pinned to CPU2 | Ring values are at driver maximum. `ethtool -c` did not report coalescing controls. |
| LAN member `lan2` | PCI `0001:11:00.0`; 1 Tx/Rx queue; TSO/GSO/GRO off; RX/TX rings 256/256; `pfifo_fast`; IRQ 101 pinned to CPU1 | Ring values are at driver maximum. `ethtool -c` did not report coalescing controls. |
| Bond `bond0` | 802.3ad; fast LACP; 500 ms MII monitor; `layer2` hash; `noqueue`; offloads on | Leave bond configuration in NetPlan. Tune and verify physical members independently; preserve the intentional LACP/hash behavior. |
| Host TCP | Congestion control `bbr` | This is host-wide TCP behavior, not a WAN-only knob. |

Current scope for Ansible design:

- Keep WAN-only qdisc, queue length, ring, and supported coalescing settings in
  a WAN profile.
- Keep `lan1` and `lan2` offload and IRQ settings per physical bond member.
  Their current rings are already at the driver maximum, and they do not report
  coalescing controls.
- Keep `bond0` LACP and hash configuration in NetPlan. Keep BBR in the
  host-wide TCP settings.
- Do not change the current baseline until a candidate shows a measurable
  benefit under its relevant workload and a rollback value is recorded.

The optimizer script applies 250 usec coalescing to WAN/LAN, then sets WAN to
30 usec. Current WAN readback is RX 249/TX 5000 usec, while the LAN devices did
not report coalescing controls. Do not encode a common coalescing value for all
three interfaces.

Foomuuri flow offload stays a later, separate stage. Existing
`/etc/foomuuri/offload.nft` is active, and offloaded flows can bypass later
forwarding-rule evaluation.

These are candidate paths, not a declaration that every script command should
be retained. Benchmark each group against a captured baseline before selecting
its desired values.

## Deployment boundary

Installing or enabling the unit is a configuration deployment and must be
coordinated with the router maintainer. Do not start the unit or reboot the
live router without a planned window and rollback. Until then, repository work
is reviewed without applying it to the router.
