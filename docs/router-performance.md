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

The live values below were read from clammy-ng on 2026-12-20 after the kernel
reboot and performance service startup. They are the current measured baseline,
not proposed replacements.

| Device/scope | Live baseline | Evidence and implication |
| --- | --- | --- |
| WAN `wan` | `st_gmac`; `ip link` reports 8 Tx/Rx queue slots, but `ethtool -l` reports 1 RX/1 TX channel; only `rx-0` and `tx-0` exist; TSO/GSO/GRO off; rings 1024/1024; latest `ethtool -c` readback RX/TX 327/5000 usec; `fq_codel`; txqueuelen 1000; IRQs 81/82 pinned to CPU3 | Rings are at driver maximum. There are no eight independent hardware channels to distribute. RX readback varied between 233, 237, 249, and 327 usec across observations without an RX write; leave RX coalescing unmanaged. |
| LAN member `lan1` | PCI `0000:01:00.0`; 1 Tx/Rx queue; TSO/GSO/GRO off; RX/TX rings 256/256; `pfifo_fast`; IRQ 86 pinned to CPU2 | Ring values are at driver maximum. `ethtool -c` did not report coalescing controls. |
| LAN member `lan2` | PCI `0001:11:00.0`; 1 Tx/Rx queue; TSO/GSO/GRO off; RX/TX rings 256/256; `pfifo_fast`; IRQ 101 pinned to CPU1 | Ring values are at driver maximum. `ethtool -c` did not report coalescing controls. |
| Bond `bond0` | 802.3ad; fast LACP; 500 ms MII monitor; `layer2` hash; `noqueue`; offloads on | Leave bond configuration in NetPlan. Tune and verify physical members independently; preserve the intentional LACP/hash behavior. |
| Host TCP | Congestion control `bbr` | This is host-wide TCP behavior, not a WAN-only knob. |

Managed profile on clammy-ng:

- The opt-in `lanefu.clammy.network_tuning` role manages the verified WAN
  rings, offloads, 5000 usec TX coalescing, `fq_codel`, and txqueuelen 1000,
  plus the LAN-member rings and offloads. The role is enabled only for
  clammy-ng and applies through the `network-tuning` tag.
- RX coalescing is deliberately unmanaged because its readback varied without
  a write. The tested 30 usec value is not part of the profile.
- The WAN and each LAN member have separate settings. `bond0` LACP and hash
  configuration remain in NetPlan.
- BBR is persisted by the overlay's separate `tcp-performance` task in
  `/etc/sysctl.d/90-router-tcp-performance.conf`. It is kept out of the general
  sysctl extras so a narrow BBR apply does not also change unrelated sysctls.
- Do not change the current baseline until a candidate shows a measurable
  benefit under its relevant workload and a rollback value is recorded.

The live script `/home/lane/tmp/optimize_by_gemini.sh` (last modified
2026-05-17) applies the CPU governor settings, stops `irqbalance`, pins WAN and
LAN IRQs, disables TSO/GSO/GRO on all three interfaces, attempts RX/TX
coalescing at 250 usec, and then sets WAN RX/TX coalescing to 30 usec. It also
sets the WAN rings to their current maximum, BBR, `fq_codel`, and txqueuelen
1000. The script suppresses errors from several `ethtool` writes, so a
successful exit is not proof that each requested value was accepted. The LAN
devices do not expose coalescing controls.

The WAN TX A/B at 1000 usec did not show a repeatable latency benefit, so TX
was restored to 5000 usec. RX readbacks of 233, 237, and 249 usec were observed
at different times without an RX coalescing write during the tests; after the
2026-12-20 kernel reboot RX read back as 327 usec, also without an RX write.
Do not persist 30 usec or a shared WAN/LAN coalescing value based on the script.
Leave RX unmanaged until the driver behavior is understood.

The CPU Ansible role intentionally manages only CPU policy. A separate opt-in
`lanefu.clammy.irq_affinity` role now preserves the measured IRQ split: it
matches IRQs by interface name, writes and verifies CPU lists, disables
`irqbalance`, and installs `irq-affinity.service` for boot and future Ansible
runs. The role was applied with the `irq-affinity` tag on 2026-12-20 without a
reboot or network restart. The oneshot reported WAN IRQs 81/82 on CPU3, LAN
IRQ 86 on CPU2, and LAN IRQ 101 on CPU1; the service result was successful.
`irqbalance` was disabled and inactive after the apply. No IRQ CPU placement
was changed from the pre-apply state.

The role is opt-in and leaves `irqbalance` untouched by default. clammy-ng
explicitly sets `router_irq_affinity_disable_irqbalance: true` because it also
opts into the measured pinning profile. Other hosts keep their normal
irqbalance behavior unless they opt into both the role and this setting. After
the 2026-12-20 kernel reboot, the service ran successfully and matched IRQs by
interface name: WAN IRQs 81/82 on CPU3, LAN IRQ 86 on CPU2, and LAN IRQ 101 on
CPU1. `irqbalance` remained disabled and inactive.

The same reboot verified startup application for all three performance
services on kernel `6.18.69-current-rockchip64`: `cpu-performance`,
`irq-affinity`, and `network-tuning` each exited successfully. The ondemand
settings, BBR, rings, offloads, WAN TX coalescing, `fq_codel`, and txqueuelen
matched the managed profile afterward. WAN RX coalescing read back as 327 usec
and remains unmanaged. WAN was routable and DNS checks succeeded after boot.

The network tuning role and BBR overlay task were applied independently with
their dedicated tags on 2026-12-20. The network service completed successfully;
live readback confirmed the configured ring sizes, disabled TSO/GSO/GRO,
5000-usec WAN TX coalescing, `fq_codel`, and WAN txqueuelen 1000. No reboot or
network service restart was used. The general `sysctl` tag was not applied as
its check mode showed it would also change existing martian logging,
conntrack, and `netdev_budget` values outside this profile.

The live `/etc/foomuuri/offload.nft` contains an active software flowtable and
a global TCP MSS clamp. The Foomuuri role now has a generic raw `.nft` drop-in
renderer; clammy-ng declares the rules as host-var content. Before the first
apply, archive the existing combined file manually outside
`/etc/foomuuri`, for example:

```bash
sudo install -D -m 0600 /etc/foomuuri/offload.nft \
  /var/backups/foomuuri/offload.nft.before-raw-drop-ins
```

After the backup checksum was verified, the role removed it and installed the
two replacement drop-ins on 2026-12-20. Foomuuri validation succeeded, the
service remained active, and the loaded ruleset showed the flowtable and MSS
clamp with nonzero counters. The archived source is at
`/var/backups/foomuuri/offload.nft.before-raw-drop-ins` (mode `0600`). This
preserves compatibility with the installed package
`0.27-2+deb13u1`; the native `foomuuri { flowtable ... }` option was added
upstream in 0.33 and is not valid for the installed version. Flowtable hits
bypass later Netfilter hooks. The current flow-add rule runs globally at
forward priority 1, before Foomuuri's zone dispatch, so established eligible
flows can skip later policy evaluation and counters. The applied configuration
preserves that live behavior pending router-lab review.

Roadmap: when a newer Foomuuri package from Debian backports is deliberately
adopted, add and verify role support for its native flowtable option while
retaining compatibility with 0.27. Do not switch configuration syntax merely
because the newer option exists upstream.

### Flowtable review and follow-up

A read-only Astra review on 2026-12-20 found the current software flowtable
reasonable as a forwarding CPU optimization, with these boundaries:

- WAN `fq_codel` is an egress queue and remains relevant to software
  flowtable traffic. It is not a rate shaper, so this configuration is not
  full SQM and should not be expected to control download-side bufferbloat.
  The earlier qdisc snapshot had no drops or backlog; it is only a point-in-
  time observation.
- `flow add` is global and runs at forward priority 1 before Foomuuri zone
  dispatch at priority 5. Initial packets continue through the ruleset, but
  later flowtable hits bypass subsequent Netfilter hooks, including later
  forward policy, logging, and counters. Native Foomuuri flowtable syntax
  would not by itself change this ordering.
- [Linux 5.13 and newer](https://docs.kernel.org/networking/nf_flowtable.html)
  can resolve VLAN flowtable paths to their lower device. The current list
  includes physical members, bond, and VLAN interfaces; some may be redundant.
  Kernel documentation does not settle the best ingress list for this bond,
  so keep the list until VLAN forwarding and LACP member/failover cases are
  validated in the router lab.
- The 2x1GbE [802.3ad bond](https://docs.kernel.org/networking/bonding.html)
  distributes flows using its hash; one flow cannot combine both members. Use
  multiple flows and inspect member counters when measuring it. WireGuard is
  not in the list and flowtable software does not accelerate its encryption.
- Keep the 1452 MSS clamp separate from flowtable experiments. The value is
  broad, while WAN MTU is 1500 and PPPoE was not observed; investigate PMTU
  failures before changing it. Check any Foomuuri `mss pmtu` option against
  installed 0.27 before considering migration.

Hardware flowtable offload is a separate kernel/driver capability enabled
with `flags offload`; it is not the same as TSO/GSO/GRO. The managed
`network_tuning` profile applies TSO/GSO/GRO off on WAN and both LAN members,
including at startup; earlier tests favored keeping those settings disabled.
Do not change them as part of flowtable work. The live drivers are
`rk_gmac-dwmac` for WAN and `r8169` for both LAN members. The running kernel
config includes `NF_FLOW_TABLE` and `NFT_FLOW_OFFLOAD`, but the current
flowtable has no hardware offload flag. The upstream [r8169
driver](https://github.com/torvalds/linux/blob/master/drivers/net/ethernet/realtek/r8169_main.c)
and [stmmac
driver](https://github.com/torvalds/linux/blob/master/drivers/net/ethernet/stmicro/stmmac/stmmac_tc.c)
sources do not show `TC_SETUP_FT` support, which is required to program
hardware flow entries. Treat hardware flow offload as unsupported for this
router unless the exact deployed driver proves otherwise; do not add
`flags offload` as a speculative tuning change. The kernel distinguishes
software `[OFFLOAD]` conntrack entries from hardware `[HW_OFFLOAD]` entries in
its [flowtable documentation](https://docs.kernel.org/networking/nf_flowtable.html).

The next useful experiment is an on/off flowtable comparison using forwarded
LAN-to-WAN traffic, not router-originated iperf. Keep client, endpoint,
duration, flow count, and offered load consistent. Record goodput, latency,
per-core softirq, retransmits, qdisc counters, and conntrack offload state.
Include multi-flow bond traffic and VLAN traffic. Change eligibility scope or
the flowtable device list only after those results and router-lab policy tests
support it.

## Incremental review and measurements

A read-only Astra review treats the settings above as the baseline and
recommends changing one variable only when repeatable measurements support it:

- **WAN:** keep the 1024/1024 rings, `fq_codel`, and queue length unless
  counters or tests show drops or backlog. If loaded latency or transmit
  completion delay remains a problem, compare TX coalescing at 1000 usec, then
  250 usec, one step per run. Each reduction can lower moderation delay but
  costs more interrupt and softirq work on the A55 CPUs. Do not jump to 30
  usec. Consider a smaller TX ring only if tests show a queueing problem.
- **WAN queues:** despite `ip link` reporting 8 Tx/Rx queue slots, read-only
  `ethtool -l` reports one RX and one TX channel, `ethtool -x` shows one RX
  ring, and sysfs exposes only `rx-0` and `tx-0`. Receive hashing is fixed off.
  Do not distribute IRQs or add XPS based on the 8-slot report. Keep RPS off
  (`rx-0/rps_cpus=0`) unless counters show the single RX/softirq path saturating
  CPU3 while another core has headroom. RPS would move only later software
  processing and adds cross-core overhead; it does not create hardware queues
  or move IRQ/NAPI work.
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

## Initial Hugh path check

Hugh can serve as the remote iperf endpoint. It has `iperf3` installed; its
service was disabled and inactive, so a temporary `iperf3 -s` listener was
started for the following short check and stopped afterward. No package or
systemd service was installed or enabled.

The public target `5.161.42.34` routes over WAN `wan`. The tunnel target
`10.98.19.1` routes over `friendnet0` on clammy-ng; label it as that actual
WireGuard path rather than `wg_ra`.

On 2026-12-20, clammy-ng itself sent single-stream TCP tests capped at 100 and
250 Mbps for 8 seconds in each direction over the public route. Both rates
were reached. Concurrent ping showed 1.1% loss, average RTT 7.1 ms, and maximum
RTT 26.3 ms. An unloaded 30-packet public ping then showed no loss and 6.3 ms
average RTT. The tunnel path was checked at 100 Mbps in both directions; both
rates were reached and concurrent ping showed no loss, 8.1 ms average RTT, and
14.8 ms maximum RTT. The forward TCP samples reported retransmits (341/499 on
the public route at 100/250 Mbps, 455 on the tunnel at 100 Mbps); reverse
samples reported none.

This is only an initial path smoke check from the router host. It does not
exercise forwarding from a LAN client or LACP member distribution. The
single-run loss/RTT and retransmit observations are not enough to justify a
WAN tuning change. Collect repeated baselines, including a wired client for
forwarded WAN and bond traffic, before any A/B.

Hugh is one remote endpoint, not a representative sample of Fios transit. The
public and tunnel tests share the same destination host and can still vary
with Internet routing, remote load, and time of day. Treat the current loss,
RTT, and retransmit results as path-specific smoke observations only. Before
changing NIC settings, repeat the same capped tests at different times and,
where an existing stable endpoint is available, include a second independent
public target. Do not provision a new cloud host just to validate these
settings. Keep endpoints, directions, stream counts, caps, and run duration
consistent within each comparison.

The kernel's 8/8 logical queue report is not a reason to tune eight WAN queues:
read-only Astra review confirmed that the current driver exposes one hardware
RX/TX channel, one RX ring, and `rx-0`/`tx-0` only. Keep XPS off and RPS off
unless later CPU/softirq counters justify a reversible one-core RPS trial.

These are candidate paths, not a declaration that every script command should
be retained. Benchmark each group against a captured baseline before selecting
its desired values.

### WAN TX coalescing check

On 2026-12-20, a temporary TX coalescing A/B was run from clammy-ng to Hugh's
public IPv4 address over `wan`. Each valid run used one TCP stream capped at
250 Mbps for 8 seconds, with 40 pings at 200 ms intervals in parallel. The
baseline was 5000 usec; the candidate was 1000 usec. The baseline averages were
5.97, 6.13, and 6.52 ms, with loss of 0%, 2.5%, and 2.5%. At 1000 usec, the
averages were 6.394, 6.035, and 6.184 ms, with loss of 2.5%, 0%, and 0%.
Throughput reached the cap in all runs. TCP retransmissions varied widely in
both groups (640–1417 at baseline and 762–1421 at 1000 usec). RX missed and
error counters stayed at zero, and the driver's cumulative RX FIFO overflow
counter did not increase during the candidate runs.

The small average RTT and loss differences are within this single endpoint's
observed run-to-run variation; they do not support a tuning change. TX
coalescing was restored to 5000 usec and read back live. Nothing was persisted
to Ansible. Hugh's temporary iperf3 listener was stopped and port 5201 was
verified closed. Repeat at another time and against an independent existing
endpoint before drawing a stronger conclusion. The comparison was capped and
does not establish behavior at gigabit saturation.

Scarif (`193.29.62.208`) provides a second public route. A one-probe
`traceroute -A` from clammy-ng showed both Hugh (`5.161.42.34`) and Scarif
sharing Verizon `AS701` and NTT `AS2914` on the first visible hops. The paths
then diverged: Hugh reached Hetzner `AS24940`, while Scarif reached `AS63473`.
Some intermediate hops did not answer and one NTT hop returned an 83 ms probe
while later hops and the destination were near 20–28 ms; do not interpret
individual intermediate-hop response times as end-to-end delay.

The same 3x 8-second, 250 Mbps, single-stream A/B was also run to Scarif with
40 parallel pings per run. At 5000 usec, ping averages were 25.552, 25.545,
and 25.656 ms; loss was 5%, 0%, and 0%. At 1000 usec, averages were 25.461,
25.822, and 25.576 ms; loss was 2.5%, 2.5%, and 0%. The receiver reported
249 Mbps throughout. Retransmits ranged from 3851 to 9455 at 5000 usec and
1310 to 6377 at 1000 usec, too variable to assign to the local coalescing
change from these short runs. There was no repeatable latency or goodput win.
TX coalescing was restored to 5000 usec, and Scarif's temporary iperf3
listener was stopped and verified closed. The 1000-usec setting remains an
unpromising candidate. The wired Ronny follow-up below covers forwarded traffic
at a 100 Mbps cap; another time window and a carefully bounded higher cap would
be needed before proposing a persistent coalescing change.

One forwarded-path A/B was also run from the workstation at
`192.168.3.177`, which routed through `192.168.3.1` over Wi-Fi (`en0`). At a
100 Mbps cap to Scarif, three 5000-usec runs delivered 73.2–82.7 Mbps; three
1000-usec runs delivered 69.1–92.8 Mbps. All runs had zero ping loss, but
gateway RTT averages varied from 3.34 to 4.83 ms and maxima reached 33.6 ms;
Scarif RTT averages varied from 27.1 to 31.0 ms and maxima reached 47.8 ms.
The Wi-Fi access path and this run-to-run spread make the comparison
inconclusive. TX coalescing was restored to 5000 usec. The wired Ronny test
below provides a follow-up without the Wi-Fi bottleneck.

### Wired Ronny forwarding check

On 2026-12-20, `ronny-1` sent single-stream TCP tests through clammy-ng to
Hugh and Scarif. Its physical uplink was 1 Gbps full duplex and its route to
both public targets used gateway `172.17.20.1`; this exercises the router's
LAN forwarding path as well as WAN egress. Each run used an 8-second 100 Mbps
cap with 32 parallel pings at 250 ms to the router gateway and test endpoint.

| Target | TX coalescing | Receiver goodput | Endpoint ping avg | Gateway ping avg | TCP retransmits |
| --- | ---: | ---: | ---: | ---: | ---: |
| Hugh | 5000 usec | 99.7–100 Mbps | 7.75–7.93 ms | 0.40–0.45 ms | 33–117 |
| Hugh | 1000 usec | 99.9–100 Mbps | 7.41–7.75 ms | 0.40–0.44 ms | 47–183 |
| Scarif | 5000 usec | 92.6–99.8 Mbps | 25.12–26.46 ms | 0.40–0.47 ms | 64–197 |
| Scarif | 1000 usec | 99.8 Mbps | 26.00–26.30 ms | 0.39–0.43 ms | 0–148 |

All pings had zero loss. The small Hugh average RTT decrease did not repeat on
Scarif, and the TCP retransmission ranges overlap heavily. Scarif goodput also
varied in one baseline run. The wired test confirms the LAN forwarding path
works at the cap and removes Wi-Fi as the bottleneck, but 100 Mbps is far below
the WAN rate and these results do not establish a coalescing win. TX was
restored to 5000 usec; temporary iperf3 listeners on both endpoints were
stopped and verified closed. Higher-load bufferbloat testing remains a
separate, deliberately bounded experiment.

## Deployment boundary

The CPU, IRQ affinity, network tuning, and BBR settings have each been applied
through their dedicated tags. The three boot oneshots were then verified after
the coordinated 2026-12-20 kernel reboot. Do not run a broad playbook without
coordination. Ephemeral NIC experiments must be read back and restored unless
they show a repeatable improvement; persist a NIC change only after a reviewed
Ansible implementation and relevant validation.
