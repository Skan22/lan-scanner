"""Uptime of each device and the numbers of the dashboard."""
from collections import Counter
from datetime import datetime, timezone

from sqlmodel import Session, col, func, select

from ..models import Device, Scan, Sighting
from . import presence

# shortcut: uptime looks at the last 500 scans of a network (~2 days at one every 5 min), store daily totals for more.
WINDOW = 500


def recent_scans(session: Session, network: str) -> list[Scan]:
    """The last scans of a network, oldest first."""
    newest = select(Scan).where(Scan.cidr == network).order_by(col(Scan.at).desc(), col(Scan.id).desc()).limit(WINDOW)
    return list(session.exec(newest))[::-1]


def device_history(session: Session, device: Device) -> list[tuple[Scan, Sighting | None, bool]]:
    """(scan, sighting or None, online?) for each recent scan since the device was first seen."""
    scans = [s for s in recent_scans(session, device.network) if s.at >= device.first_seen]
    rows = session.exec(select(Sighting).where(Sighting.device_id == device.id,
                                               Sighting.scan_id >= min((s.id for s in scans), default=0)))
    sightings = {s.scan_id: s for s in rows}
    online = presence.replay([s.id in sightings for s in scans])
    return [(scan, sightings.get(scan.id), on) for scan, on in zip(scans, online)]


def device_stats(history: list[tuple]) -> dict:
    seen = [sighting for _, sighting, _ in history if sighting]
    latencies = [s.latency_ms for s in seen if s.latency_ms is not None]
    return {
        "uptime_percent": presence.uptime_percent([online for _, _, online in history]),
        "scans_seen": len(seen),
        "scans_total": len(history),
        "avg_latency_ms": round(sum(latencies) / len(latencies), 1) if latencies else None,
    }


def start_of_today() -> datetime:
    """Midnight where the hub runs, in UTC: "today" is the user's day."""
    midnight = datetime.now().astimezone().replace(hour=0, minute=0, second=0, microsecond=0)
    return midnight.astimezone(timezone.utc).replace(tzinfo=None)


def dashboard(session: Session, today: datetime) -> dict:
    devices = session.exec(select(Device)).all()
    online = sum(d.online for d in devices)
    uptimes = []
    for network in {d.network for d in devices}:
        scans = recent_scans(session, network)
        first_id = min((s.id for s in scans), default=0)
        seen = set(session.exec(select(Sighting.device_id, Sighting.scan_id).where(Sighting.scan_id >= first_id)))
        for d in devices:
            if d.network == network:
                history = presence.replay([(d.id, s.id) in seen for s in scans if s.at >= d.first_seen])
                uptimes.append(presence.uptime_percent(history))
    return {
        "total": len(devices),
        "online": online,
        "offline": len(devices) - online,
        "new_today": sum(d.first_seen >= today and not d.baseline for d in devices),
        "untrusted": sum(not d.trusted for d in devices),
        "uptime_percent": round(sum(uptimes) / len(uptimes), 1) if uptimes else 0.0,
        "scans": session.exec(select(func.count()).select_from(Scan)).one(),
        "last_scan_at": session.exec(select(func.max(Scan.at))).one(),
        "by_type": dict(Counter(d.type for d in devices)),
    }
