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

## Incremental review and measurements

A read-only Astra review treats the settings above as the baseline and
recommends changing one variable only when repeatable measurements support it:

- **WAN:** keep the 1024/1024 rings, `fq_codel`, and queue length unless
  counters or tests show drops or backlog. If loaded latency or transmit
  completion delay remains a problem, compare TX coalescing at 1000 usec, then
  250 usec, one step per run. Each reduction can lower moderation delay but
  costs more interrupt and softirq work on the A55 CPUs. Do not jump to 30
  usec. Consider a smaller TX ring only if tests show a queueing problem.
- **LAN members:** keep the 256/256 rings, offload state, and CPU2/CPU1 IRQ
  split while results remain good. The live RTL8125 devices did not report
  coalescing controls, so do not try to tune them. If LAN workloads prove CPU
  bound, evaluate one of GRO, GSO, or TSO at a time on the affected member.
- **Bond:** keep 802.3ad and `layer2` hashing. A single flow between one host
  pair will not use both members; use parallel flows and multiple host pairs
  to judge distribution. Consider another hash policy only if member counters
  show sustained imbalance under diverse traffic and the switch behavior is
  verified.
- **CPU and IRQs:** preserve the WAN IRQs on CPU3 and LAN IRQs on CPU2/CPU1 as
  the baseline. Consider distributing independent WAN IRQs only if CPU3 is
  saturated, another core has headroom, and the queue-to-IRQ mapping supports
  it. Avoid blanket RPS/XPS changes without evidence.
- **Host TCP:** preserve BBR absent workload evidence for a change.

Use repeatable baselines before any A/B: three unloaded and loaded bufferbloat
runs; WireGuard iperf3 at one and several parallel streams in both directions;
and LACP single-stream, parallel-stream, and multiple-host-pair runs. Keep the
client, path, and load consistent. Compare latency percentiles and goodput with
per-core/softirq load, softnet drops/time-squeeze, qdisc drops/backlog, NIC
counters, and per-member byte counters. Change one setting per run and revert
if the gain is within run-to-run noise or CPU cost and drops worsen. Use
`mpstat` only if it is already installed; the `/proc` counters can provide the
core/softirq evidence without adding a permanent package to the router.

These are candidate paths, not a declaration that every script command should
be retained. Benchmark each group against a captured baseline before selecting
its desired values.

## Deployment boundary

Installing or enabling the unit is a configuration deployment and must be
coordinated with the router maintainer. Do not start the unit or reboot the
live router without a planned window and rollback. Until then, repository work
is reviewed without applying it to the router.
