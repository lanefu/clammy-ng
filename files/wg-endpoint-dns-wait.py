#!/usr/bin/env python3
"""Wait until hostname-based WireGuard peer endpoints resolve."""

import argparse
import ipaddress
import socket
import sys
import time
from pathlib import Path


def hostname_endpoints(config_path: Path) -> list[str]:
    hosts: list[str] = []
    for line_number, raw_line in enumerate(config_path.read_text().splitlines(), 1):
        line = raw_line.split("#", 1)[0].strip()
        key, separator, value = line.partition("=")
        if not separator or key.strip().lower() != "endpoint":
            continue

        endpoint = value.strip()
        if endpoint.startswith("["):
            host, closing, remainder = endpoint[1:].partition("]")
            if not closing or not remainder.startswith(":"):
                raise ValueError(f"{config_path}:{line_number}: malformed Endpoint")
        else:
            host, separator, port = endpoint.rpartition(":")
            if not separator or not port:
                raise ValueError(f"{config_path}:{line_number}: malformed Endpoint")

        host = host.strip()
        try:
            ipaddress.ip_address(host)
        except ValueError:
            if host and host not in hosts:
                hosts.append(host)

    return hosts


def unresolved(hosts: list[str]) -> list[str]:
    missing = []
    for host in hosts:
        try:
            socket.getaddrinfo(host, None, type=socket.SOCK_DGRAM)
        except socket.gaierror:
            missing.append(host)
    return missing


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path, help="WireGuard interface config")
    parser.add_argument("--timeout", type=float, default=120, help="maximum wait in seconds")
    parser.add_argument("--interval", type=float, default=5, help="retry interval in seconds")
    args = parser.parse_args()

    try:
        hosts = hostname_endpoints(args.config)
    except (OSError, ValueError) as exc:
        print(f"wg-endpoint-dns-wait: {exc}", file=sys.stderr)
        return 1

    # IP-literal-only configs need no DNS and should pass immediately.
    if not hosts:
        return 0

    deadline = time.monotonic() + args.timeout
    while True:
        missing = unresolved(hosts)
        if not missing:
            return 0
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            print(
                "wg-endpoint-dns-wait: timed out resolving: " + ", ".join(missing),
                file=sys.stderr,
            )
            return 1
        time.sleep(min(args.interval, remaining))


if __name__ == "__main__":
    raise SystemExit(main())
