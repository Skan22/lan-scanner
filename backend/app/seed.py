"""`python -m app.seed`: fills the database with a believable home network, to demo without a phone.

The scans go through the same `ingest_scan` as a real phone: nothing here is written by hand.
"""
import argparse
import random
import sys
from dataclasses import dataclass
from datetime import datetime, timedelta

from sqlalchemy import Engine
from sqlmodel import Session, delete, select

from .config import Settings
from .db import open_engine, open_session, utc_now
from .models import Client, Device, Event, Scan, Sighting
from .schemas import HostIn, ScanIn
from .services.ingest import ingest_scan, update_device
from .services.pairing import hash_token, new_token

CIDR = "192.168.1.0/24"
GATEWAY = "192.168.1.1"
SCANS = 40
EVERY = timedelta(hours=3)


@dataclass
class Fake:
    ip: str
    hostname: str | None = None
    mac: str | None = None
    ports: tuple = ()
    latency: float = 15
    presence: float = 1.0  # chance to answer a scan
    first: int = 0  # number of its first scan
    last: int = SCANS  # it is gone from this scan on


HOME = [
    Fake(GATEWAY, "Router", "50:C7:BF:12:34:56", (53, 80, 443), 2),
    Fake("192.168.1.10", "Samsung-TV", "00:00:F0:4A:11:02", (8080,), 9, 0.8),
    Fake("192.168.1.11", "Chromecast-Bedroom", None, (8008, 8009), 14, 0.9),
    Fake("192.168.1.20", "DESKTOP-OFFICE", "00:12:F0:77:A1:3C", (139, 445), 4, 0.75),
    Fake("192.168.1.21", "Sarras-MacBook", "F0:D1:A9:5E:20:B7", (22,), 11, 0.6),
    Fake("192.168.1.22", "raspberrypi", "B8:27:EB:0C:44:19", (22, 80), 5),
    Fake("192.168.1.30", "Sarras-iPhone", None, (62078,), 24, 0.85),
    Fake("192.168.1.31", "Galaxy-A54", None, (), 31, 0.85),
    Fake("192.168.1.32", "Redmi-Note-12", None, (), 28, 0.8, first=6),
    Fake("192.168.1.40", "EPSON-L3250", "00:00:48:9D:3E:71", (80, 631, 9100), 18, 0.9),
    Fake("192.168.1.50", "ESP32-LivingRoom-Lamp", "24:0A:C4:81:6F:D0", (80,), 42),
    Fake("192.168.1.51", "IPCam-Door", None, (80, 554), 37, 0.95),
    Fake("192.168.1.60", "Guest-Laptop", None, (445,), 22, 1.0, first=14, last=20),
    Fake("192.168.1.77", None, None, (), 63, 1.0, first=SCANS - 1),  # the stranger of the demo
]


class NotSeedData(Exception):
    """The database holds the history of real phones."""


def seed(engine: Engine, reset: bool = False, now: datetime | None = None) -> dict:
    """Returns the summary of the last scan."""
    now = now or utc_now()
    rng = random.Random(7)  # the same network at every run
    with open_session(engine) as session:
        if not reset and session.exec(select(Client).where(Client.is_seed == False)).first():  # noqa: E712
            raise NotSeedData
        for table in (Event, Sighting, Scan, Device, Client):
            session.exec(delete(table))
        client = Client(name="Demo phone", token_hash=hash_token(new_token()), created_at=now, is_seed=True)
        session.add(client)
        session.commit()
        for n in range(SCANS):
            scan = _scan(n, now - EVERY * (SCANS - 1 - n), rng)
            saved, _ = ingest_scan(session, client, scan, now)
            _like_a_user(session, client, n, saved.at)
        return saved.summary


def _scan(n: int, finished: datetime, rng: random.Random) -> ScanIn:
    last = n >= SCANS - 2  # a fixed ending, so the demo always shows the same thing
    asleep_at_the_end = {"Sarras-MacBook"}
    hosts = []
    for f in HOME:
        here = f.first <= n < f.last
        answers = f.hostname not in asleep_at_the_end if last else n in (0, f.first) or rng.random() < f.presence
        if here and answers:
            hosts.append(HostIn(ip=f.ip, hostname=f.hostname, mac=f.mac, open_ports=list(f.ports),
                                latency_ms=round(f.latency * rng.uniform(0.8, 1.3), 1)))
    return ScanIn(ssid="Dar_WiFi 5G", cidr=CIDR, gateway_ip=GATEWAY, started_at=finished - timedelta(seconds=12),
                  finished_at=finished, hosts=hosts)


def _like_a_user(session: Session, client: Client, n: int, at: datetime) -> None:
    """The family renames the TV, and accepts the new phone and the guest."""
    actions = {3: ("Samsung-TV", "Living room TV", None), 7: ("Redmi-Note-12", None, True), 15: ("Guest-Laptop", None, True)}
    if n in actions:
        hostname, label, trusted = actions[n]
        device = session.exec(select(Device).where(Device.hostname == hostname)).one()
        update_device(session, device, label, trusted, client.name, at + timedelta(minutes=2))


def main() -> None:
    parser = argparse.ArgumentParser(description="Create a demo network in the hub's database.")
    parser.add_argument("--reset", action="store_true", help="erase EVERYTHING first, real data and pairings included")
    args = parser.parse_args()
    settings = Settings()
    try:
        summary = seed(open_engine(settings.db_path), args.reset)
    except NotSeedData:
        sys.exit(f"{settings.db_path} contains phones paired for real. Nothing was changed.\n"
                 "Run again with --reset to erase everything (phones must pair again).")
    print(f"Demo network ready in {settings.db_path}: {len(HOME)} devices, {SCANS} scans, {summary['online']} online.")


if __name__ == "__main__":
    main()
