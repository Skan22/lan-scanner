"""Who is who? The same rule as the Flutter app (lib/models/device.dart, scan_controller.dart)."""
import re


def normalize_mac(mac: str) -> str:
    """"f0-d1-a9-12-34-56" → "F0:D1:A9:12:34:56". Raises ValueError when it is not a MAC."""
    if not re.fullmatch(r"([0-9A-Fa-f]{2}([:-]?)(?:[0-9A-Fa-f]{2}\2){4}[0-9A-Fa-f]{2})", mac):
        raise ValueError("not a MAC address")
    digits = re.sub("[:-]", "", mac).upper()
    return ":".join(digits[i:i + 2] for i in range(0, 12, 2))


def key_for(ip: str, mac: str | None, hostname: str | None) -> str:
    """The best clue we have: the MAC, else the hostname, else the IP."""
    if mac:
        return f"mac:{mac}"
    return f"host:{hostname.lower()}" if hostname else f"ip:{ip}"


def match_hosts(hosts: list, devices: list) -> list[tuple]:
    """Pairs every scanned host with (its key, the known device or None).

    A name lookup can fail in one scan and work in the next. So a host without a MAC, on the IP
    of a device that has no MAC either, is that same device.
    """
    known = {d.key: d for d in devices}
    by_ip = {}
    for d in devices:
        if d.mac is None:
            by_ip.setdefault(d.ip, []).append(d)
    used = set()
    pairs = []
    for host in hosts:
        key = key_for(host.ip, host.mac, host.hostname)
        device = known.get(key)
        if device is None and host.mac is None:
            device = next((d for d in by_ip.get(host.ip, []) if d.key not in used), None)
        if device is not None:
            key = device.key
        used.add(key)
        pairs.append((key, device))
    return pairs
