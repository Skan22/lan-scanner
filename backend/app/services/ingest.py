"""The heart of the hub: a scan arrives from a phone and is merged into the shared history.

The rules live in small pure modules (identity, presence, diff, classify). This file only applies
them in order and saves everything in ONE transaction: a scan is stored completely or not at all.
The caller holds `write_lock`, so two phones never merge at the same time.
"""
from datetime import datetime

from sqlmodel import Session, col, func, select

from ..models import Client, Device, Event, Scan, Sighting
from ..schemas import HostIn, ScanIn
from . import presence
from .classify import classify
from .diff import diff
from .identity import match_hosts
from .vendors import vendor_for


def ingest_scan(session: Session, client: Client, data: ScanIn, now: datetime) -> tuple[Scan, list[tuple[Event, Device]]]:
    """Stores a scan. Returns it with the events it caused, each with its device."""
    # 1. A phone that did not get our answer sends the same scan again: do nothing twice.
    again = session.exec(select(Scan).where(Scan.client_id == client.id, Scan.started_at == data.started_at)).first()
    if again:
        return again, []

    at = min(data.finished_at, now)  # a phone with a wrong clock must not block the others
    latest = session.exec(select(func.max(Scan.at)).where(Scan.cidr == data.cidr)).one()
    is_late = latest is not None and at < latest  # it waited in the phone's offline queue

    # 2. Match each host with a device of THIS network. Other networks are not touched.
    devices = list(session.exec(select(Device).where(Device.network == data.cidr).order_by(col(Device.id))))
    baseline = not devices
    known = {d.key for d in devices}
    before = {d.key: d.ip for d in devices if d.online}
    by_key = {d.key: d for d in devices}
    seen: dict[str, HostIn] = {}
    for host, (key, _) in zip(data.hosts, match_hosts(data.hosts, devices)):
        seen[key] = host
        if key not in by_key:
            by_key[key] = Device(network=data.cidr, key=key, ip=host.ip, mac=host.mac, hostname=host.hostname,
                                 vendor=host.vendor, online=not is_late, trusted=baseline, baseline=baseline,
                                 first_seen=at, last_seen=at)
            session.add(by_key[key])

    # 3. Update what we know. A late scan is only history: the present stays as it is.
    changes = []
    if is_late:
        for key in seen:
            by_key[key].first_seen = min(by_key[key].first_seen, at)
        for key in seen.keys() - known:
            _learn(by_key[key], seen[key], gateway_ip=None)  # the present router stays the router
    else:
        for key, device in by_key.items():
            device.online, device.missed = presence.after_scan(device.online, device.missed, key in seen)
            if key in seen:
                device.ip, device.last_seen = seen[key].ip, at
                _learn(device, seen[key], data.gateway_ip)
        if any(by_key[k].is_gateway for k in seen):  # the router was replaced: only one per network
            for key in known - seen.keys():
                by_key[key].is_gateway = False
        after = {key: d.ip for key, d in by_key.items() if d.online}
        changes = diff(before, after, known, baseline)

    # 4. Save the scan, who was seen, and the events.
    count = lambda kind: sum(c[0] == kind for c in changes)  # noqa: E731
    scan = Scan(client_id=client.id, client_name=client.name, ssid=data.ssid, cidr=data.cidr, gateway_ip=data.gateway_ip,
                started_at=data.started_at, finished_at=data.finished_at, at=at, host_count=len(seen),
                summary={"hosts": len(seen), "new": count("newDevice"), "joined": count("joined"),
                         "left": count("left"), "ip_changed": count("ipChanged"),
                         "online": sum(d.online for d in by_key.values()), "baseline": baseline})
    session.add(scan)
    session.flush()  # gives the new rows their ids
    for key, host in seen.items():
        session.add(Sighting(scan_id=scan.id, device_id=by_key[key].id, ip=host.ip, latency_ms=host.latency_ms,
                             open_ports=host.open_ports))
    events = [(Event(type=kind, at=at, device_id=by_key[key].id, device_name=by_key[key].name, detail=detail,
                     client_name=client.name), by_key[key]) for kind, key, detail in changes]
    session.add_all(e for e, _ in events)
    session.commit()
    return scan, events


def _learn(device: Device, host: HostIn, gateway_ip: str | None) -> None:
    """Keeps the best information: a scan that found less does not erase what we knew."""
    device.mac = host.mac or device.mac
    device.hostname = host.hostname or device.hostname
    device.vendor = host.vendor or device.vendor or (vendor_for(device.mac) if device.mac else None)
    device.open_ports = host.open_ports or device.open_ports
    device.latency_ms = host.latency_ms if host.latency_ms is not None else device.latency_ms
    if gateway_ip:
        device.is_gateway = host.ip == gateway_ip
    device.type = classify(device.is_gateway, device.hostname, device.vendor, device.open_ports)


def update_device(session: Session, device: Device, label: str | None, trusted: bool | None, client_name: str,
                  now: datetime) -> list[tuple[Event, Device]]:
    """Rename and/or trust a device. None = leave it as it is; the same value again = no event."""
    changes = []
    if label is not None and label != device.label:
        changes.append(("renamed", f"{device.name} → {label}"))
        device.label = label
    if trusted is not None and trusted != device.trusted:
        changes.append(("trustedChanged", "Trusted" if trusted else "Not trusted"))
        device.trusted = trusted
    events = [Event(type=kind, at=now, device_id=device.id, device_name=device.name, detail=detail,
                    client_name=client_name) for kind, detail in changes]
    session.add_all([device, *events])
    session.commit()
    return [(e, device) for e in events]
