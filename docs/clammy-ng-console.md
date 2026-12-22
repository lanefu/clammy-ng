# Clammy-ng Console

The optional read-only console runs under the dedicated `clammy-console`
system account. It reads `/sys/class/net` interface counters and dnsmasq lease
rows from `/var/lib/misc/dnsmasq.leases`; it does not write router or network
configuration. The lease file is world-readable on the router. Interface
history and the last-good lease sample stay in RAM. The collector exposes a
group-restricted Unix socket at `/run/clammy-ng-console/collector.sock`, owned
by `clammy-console:lane` with mode `0660`.

Unbound metrics are sampled independently every 15 seconds via the fixed
`/usr/sbin/unbound-control stats_noreset` command. The account has a validated
sudoers allowlist for that command plus fixed WireGuard status queries
(`/usr/bin/wg show all latest-handshakes` and `/usr/bin/wg show all transfer`),
with timestamp caching disabled and environment reset. WireGuard outputs are
parsed into peer ordinals; public keys are not retained or exposed. The
collector filters aggregate query, cache, timeout,
recursion-time, and request-list metrics; the command has a three-second
deadline. `IPAddressDeny=any` plus `IPAddressAllow=localhost` limits the
service to loopback, and `RestrictAddressFamilies` permits Unix, IP, and
netlink sockets for the local collector, Unbound control socket, and read-only
kernel neighbor query. `NoNewPrivileges=false`
allows the narrowly scoped setuid sudo path; the command itself cannot modify
Unbound configuration. The TUI labels counter-derived rates and interval cache
hit percentage separately from all-time averages. Failed reads retain
last-good data and report stale/unavailable status without implying that DNS
is down.

Interface counters are sampled every five seconds and DHCP leases every
fifteen seconds, independent of viewer requests. Client reads and writes have
deadlines and an eight-client cap. TUI socket I/O runs on a background worker,
so a delayed collector does not block input or rendering.

Build ARM64 static binaries from the app repo using Docker:

```sh
docker build --platform linux/arm64 -t clammy-ng-console-dev-arm64 .
docker run --rm --platform linux/arm64 \
  -v "$PWD:/workspace" -w /workspace clammy-ng-console-dev-arm64 \
  cargo rustc --release --locked -p console-collector \
  --bin console-collector -- -C link-arg=-static
docker run --rm --platform linux/arm64 \
  -v "$PWD:/workspace" -w /workspace clammy-ng-console-dev-arm64 \
  cargo rustc --release --locked -p console-tui \
  --bin console-tui -- -C link-arg=-static
```

Install only the console components on the home router:

```sh
ansible-playbook -b playbooks/clammy_console.yml --limit clammy-ng \
  --tags clammy-console \
  -e clammy_console_artifact_dir=/Users/lane/GIT/EMPIRE/projects/clammy-ng-console/target/release-arm64/release
```

Start the interface over SSH:

```sh
ssh -t clammy-ng /usr/local/bin/console-tui
```

Use `1`–`7` or click the navigation tabs. Screen 2 shows traffic; screen 3
shows current DHCP leases. Press `/` to search hostname, IP, MAC/client ID, or
IPv4 CIDR; use arrows, mouse wheel, and row clicks to move through results.
The lease column distinguishes expired, finite, and infinite validity. The
TUI does not infer device presence from a DHCP lease. Press `q` to quit.

Press `v` on Screen 3 to switch between DHCP leases and the passive IPv6
neighbor list. It joins observed IPv6 addresses to dnsmasq hostnames by MAC,
shows the dynamic link and NDP state, and omits entries marked as routers.
Link-local addresses are omitted by default.
Screen 5 shows Unbound telemetry; Chrony remains pending. The Overview avoids
repeating WAN as another interface row and summarizes interface, DHCP, and
Unbound source states.

To roll back the optional install:

```sh
ansible-playbook -b playbooks/clammy_console.yml --limit clammy-ng \
  --tags clammy-console -e clammy_console_state=absent
```
