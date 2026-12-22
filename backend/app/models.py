"""The SQLite tables. Every datetime is stored as UTC, without a time zone."""
from typing import Optional

from pydantic import NaiveDatetime
from sqlalchemy import JSON, Column, Index, UniqueConstraint
from sqlmodel import Field, SQLModel


class Client(SQLModel, table=True):
    """A paired phone. We keep only the hash of its token: a stolen database gives no access."""

    id: Optional[int] = Field(default=None, primary_key=True)
    name: str
    token_hash: str = Field(unique=True, index=True)
    created_at: NaiveDatetime
    is_seed: bool = False


class Scan(SQLModel, table=True):
    __table_args__ = (
        UniqueConstraint("client_id", "started_at"),  # the same upload twice = one scan
        Index("ix_scan_cidr_at", "cidr", "at"),
    )

    id: Optional[int] = Field(default=None, primary_key=True)
    client_id: int = Field(foreign_key="client.id")
    client_name: str
    ssid: str
    cidr: str
    gateway_ip: Optional[str] = None
    started_at: NaiveDatetime
    finished_at: NaiveDatetime
    at: NaiveDatetime  # finished_at, but never in the future: used to put scans in order
    host_count: int
    summary: dict = Field(sa_column=Column(JSON, nullable=False))


class Device(SQLModel, table=True):
    __table_args__ = (UniqueConstraint("network", "key"),)

    id: Optional[int] = Field(default=None, primary_key=True)
    network: str = Field(index=True)  # the cidr it was seen on
    key: str
    ip: str
    label: Optional[str] = None  # name typed by a user
    mac: Optional[str] = None
    hostname: Optional[str] = None
    vendor: Optional[str] = None
    type: str = "unknown"
    online: bool = True
    missed: int = 0  # scans in a row without an answer
    trusted: bool = False
    baseline: bool = False  # found by the first scan of its network
    is_gateway: bool = False
    open_ports: list[int] = Field(default_factory=list, sa_column=Column(JSON, nullable=False))
    latency_ms: Optional[float] = None
    first_seen: NaiveDatetime
    last_seen: NaiveDatetime

    @property
    def name(self) -> str:
        return self.label or self.hostname or self.vendor or self.ip

    @property
    def is_new(self) -> bool:
        return not self.baseline and not self.trusted


class Sighting(SQLModel, table=True):
    """One device answered in one scan."""

    scan_id: int = Field(foreign_key="scan.id", primary_key=True)
    device_id: int = Field(foreign_key="device.id", primary_key=True, index=True)
    ip: str
    latency_ms: Optional[float] = None
    open_ports: list[int] = Field(default_factory=list, sa_column=Column(JSON, nullable=False))


class Event(SQLModel, table=True):
    id: Optional[int] = Field(default=None, primary_key=True)
    type: str
    at: NaiveDatetime = Field(index=True)
    device_id: int = Field(foreign_key="device.id", index=True)
    device_name: str  # the name at that moment
    detail: str = ""
    client_name: str
