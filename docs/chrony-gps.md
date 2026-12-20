# Router GPS time source

The home router has a u-blox 7 USB receiver, mapped by udev to
`/dev/gps-ublox7`. GPSD runs on the host (not in a container), reads it
continuously with `-n`, and exports NMEA time through System V shared memory to
Chrony's SHM refclock.

The receiver reports USB vendor/product IDs `1546:01a7`, but no unique
hardware serial. The udev rule matches that model and gives it a stable name;
do not attach another identical receiver expecting the rule to distinguish
the physical units.

## Accuracy limits and policy

- This receiver is USB CDC ACM NMEA only. There is no PPS pin or PPS device.
  Do not configure SHM 1, PPS, or GPIO PPS settings.
- USB/NMEA timing is much less precise than PPS. A valid 3D position fix does
  not imply precise UTC timing. Use the GPS as a comparison and offline
  fallback source, not as the normal clock while network NTP is healthy.
- Keep the network sources preferred. `clock.nyc.he.net` is the explicitly
  preferred source; the four `0–3.us.pool.ntp.org` pool entries provide more
  U.S. sources. The NTP Pool has a U.S. zone, but no documented U.S. East Coast
  zone; its DNS can return geographically close servers.
- The current refclock configuration is:

  ```text
  refclock SHM 0 refid GPS poll 4 dpoll 0 precision 1e-1 offset 0.062603 delay 0.2
  ```

  GPSD reads the device at a 1-second cycle. Chrony uses conservative precision
  and delay estimates for USB NMEA and applies the measured bias correction.
  Do not use `noselect` if GPS should become an automatic fallback.
- A 15-minute `ntpshmmon` comparison collected 896 samples with mean
  `Clock - Real = +0.062603 s`, sample standard deviation `0.003410 s`, and
  range `+0.053894 s` to `+0.073334 s`. This means the receiver timestamp
  lagged the system clock by that mean, so the refclock correction is
  `offset 0.062603`. It centers GPS samples against the NTP-disciplined clock.
  This is calibration against that clock, not a guarantee of absolute
  GPS accuracy. Recheck the residual over time and recalibrate only if it
  remains stably biased. After applying the correction, a short Chrony check
  showed GPS residuals near 1 ms and about 3 ms sample scatter; keep observing
  before treating those values as long-term performance.
- Do not run `chronyc makestep` as part of GPS testing. Keep NTP selected and
  compare the GPS residual over time. There is no PPS source to tune.

## IPC and service details

GPSD writes SHM 0 as root, while Chrony runs as `_chrony`. The Chrony service
needs `CAP_IPC_OWNER` to attach to that segment. The two services run in the
host IPC namespace.

Chrony's command socket also requires the package-managed `_chrony` account on
Debian. A systemd dynamic user creates a private runtime directory with a
different UID, and Chronyd disables its command socket with a “Wrong owner of
/run/chrony” log message. The router therefore disables `DynamicUser` for
Chrony and sets both service user and group to `_chrony`. This makes privileged
commands such as `chronyc serverstats` available again while preserving the
role's dynamic-user defaults for other hosts.

## Internal NTP clients

DHCP option 42 advertises `192.168.3.1`, the router's internal address, to all
configured DHCP scopes. That address reaches Chrony from the other routed
internal VLANs as well. Chrony's `allow` rules cover the private internal
address ranges.

Foomuuri already permits internal NTP to the router: user, server, DMZ, test,
and gateway zones have permissive internal policies, while the restricted IoT,
Intranet-of-Things, and Armbian-test zones explicitly allow UDP/123. WAN to
router policy does not allow NTP. `chronyc clients` has shown the NAS and
Sonoff clients reaching Chrony, confirming the service and internal path are
working. DHCP clients adopt the new server as they renew their leases.

## Checks

```sh
systemctl is-active gpsd.service chrony
gpspipe -w -n 10
chronyc sources -v
chronyc sourcestats -v
chronyc tracking
chronyc serverstats
chronyc clients
```

`gpspipe` should show the `/dev/gps-ublox7` device with `mode: 3`. In
`chronyc sources -v`, a network source should remain `^*`; GPS should have a
nonzero Reach once samples arrive, and its residual should remain visible for
comparison. A GPS offset around tens of milliseconds is expected for this
USB/NMEA path. `serverstats` and `clients` should not return `501 Not
authorised`; if Chronyd logs a runtime-directory owner mismatch, check that
the service uses `_chrony` and `DynamicUser=no`.

For a no-disk-write NTP0 comparison, run this on the router for 15 minutes and
calculate the mean and sample standard deviation from the `Clock - Real`
columns:

```sh
ntpshmmon -t 900
```

Do not infer receiver accuracy from GPS position fields or Chrony's tracking
RMS alone. Chrony tracking RMS describes the system clock against its selected
source, which should remain network NTP during this test.
