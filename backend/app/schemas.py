"""The JSON that goes in and out of the API (camelCase), with its validation."""
import ipaddress
from datetime import datetime, timezone
from enum import StrEnum
from typing import Annotated, Literal, Optional

from pydantic import AfterValidator, BaseModel, BeforeValidator, ConfigDict, Field, PlainSerializer, model_validator
from pydantic.alias_generators import to_camel

from . import models
from .services.identity import normalize_mac


class DeviceType(StrEnum):
    router = "router"
    phone = "phone"
    computer = "computer"
    tv = "tv"
    printer = "printer"
    iot = "iot"
    unknown = "unknown"


class EventType(StrEnum):
    newDevice = "newDevice"
    joined = "joined"
    left = "left"
    ipChanged = "ipChanged"
    renamed = "renamed"
    trustedChanged = "trustedChanged"


def to_utc(value: datetime) -> datetime:
    """Any time zone → UTC without a time zone, as in the database. No time zone given = UTC."""
    if value.tzinfo is None:
        return value
    try:
        return value.astimezone(timezone.utc).replace(tzinfo=None)
    except OverflowError as e:
        raise ValueError("date out of range") from e


def _ipv4(value: str) -> str:
    return str(ipaddress.IPv4Address(value))


def _cidr(value: str) -> str:
    return str(ipaddress.IPv4Network(value, strict=False))


def _blank_to_none(value):
    """The app may send "" for "unknown": an empty hostname must not become an identity."""
    return value.strip() or None if isinstance(value, str) else value


UtcIn = Annotated[datetime, AfterValidator(to_utc)]
UtcOut = Annotated[datetime, PlainSerializer(lambda d: d.isoformat() + "Z", return_type=str)]
IPv4 = Annotated[str, Field(max_length=15), AfterValidator(_ipv4)]
Mac = Annotated[str, Field(max_length=17), AfterValidator(normalize_mac)]
Port = Annotated[int, Field(ge=1, le=65535)]
Latency = Annotated[float, Field(ge=0, le=60_000, allow_inf_nan=False)]
Text = Annotated[str, Field(max_length=120)]


class Api(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


def example(value: dict) -> ConfigDict:
    return ConfigDict(json_schema_extra={"examples": [value]})


# ---------- examples shown in Swagger ----------

_EVENT = {"id": 42, "type": "newDevice", "at": "2026-12-23T09:00:12Z", "deviceId": 7, "deviceName": "Galaxy-A54",
          "detail": "192.168.1.31", "clientName": "Mahmoud's phone"}
_DEVICE = {"id": 7, "key": "host:galaxy-a54", "name": "Galaxy-A54", "label": None, "ip": "192.168.1.31", "mac": None,
           "hostname": "Galaxy-A54", "vendor": None, "type": "phone", "online": True, "trusted": False, "isNew": True,
           "isGateway": False, "openPorts": [], "latencyMs": 18.4, "firstSeen": "2026-12-23T09:00:12Z",
           "lastSeen": "2026-12-23T09:00:12Z", "network": "192.168.1.0/24"}
_SUMMARY = {"hosts": 2, "new": 1, "joined": 0, "left": 0, "ipChanged": 0, "online": 2, "baseline": False}
_SCAN = {"id": 12, "ssid": "Dar_WiFi 5G", "cidr": "192.168.1.0/24", "gatewayIp": "192.168.1.1",
         "startedAt": "2026-12-23T09:00:00Z", "finishedAt": "2026-12-23T09:00:12Z", "clientName": "Mahmoud's phone",
         "hostCount": 2}
_UPTIME = {"uptimePercent": 96.5, "scansSeen": 28, "scansTotal": 29, "avgLatencyMs": 17.9}
_NODES = [{"id": 1, "key": "mac:50:C7:BF:12:34:56", "name": "Router", "ip": "192.168.1.1", "type": "router",
           "online": True, "trusted": True, "isNew": False, "isGateway": True, "latencyMs": 2.1},
          {"id": 7, "key": "host:galaxy-a54", "name": "Galaxy-A54", "ip": "192.168.1.31", "type": "phone",
           "online": True, "trusted": False, "isNew": True, "isGateway": False, "latencyMs": 18.4}]


# ---------- requests ----------

class PairIn(Api):
    model_config = example({"code": "123456", "clientName": "Mahmoud's phone"})
    code: str = Field(max_length=64)
    client_name: Annotated[str, BeforeValidator(lambda v: v.strip() if isinstance(v, str) else v),
                           Field(min_length=1, max_length=60)]


class HostIn(Api):
    ip: IPv4
    mac: Annotated[Optional[Mac], BeforeValidator(_blank_to_none)] = None
    hostname: Annotated[Optional[Text], BeforeValidator(_blank_to_none)] = None
    vendor: Annotated[Optional[Text], BeforeValidator(_blank_to_none)] = None
    open_ports: list[Port] = Field(default=[], max_length=100)
    latency_ms: Optional[Latency] = None


class ScanIn(Api):
    model_config = example({
        "ssid": "Dar_WiFi 5G", "cidr": "192.168.1.0/24", "gatewayIp": "192.168.1.1",
        "startedAt": "2026-12-23T09:00:00Z", "finishedAt": "2026-12-23T09:00:12Z",
        "hosts": [
            {"ip": "192.168.1.1", "mac": "50:C7:BF:12:34:56", "hostname": "Router", "openPorts": [53, 80], "latencyMs": 2.1},
            {"ip": "192.168.1.31", "hostname": "Galaxy-A54", "openPorts": [], "latencyMs": 18.4},
        ],
    })
    ssid: Text
    cidr: Annotated[str, Field(max_length=18), AfterValidator(_cidr)]
    gateway_ip: Annotated[Optional[IPv4], BeforeValidator(_blank_to_none)] = None
    started_at: UtcIn
    finished_at: UtcIn
    hosts: list[HostIn] = Field(max_length=1024)

    @model_validator(mode="after")
    def _in_order(self):
        if self.finished_at < self.started_at:
            raise ValueError("finishedAt is before startedAt")
        return self


class DevicePatch(Api):
    model_config = example({"label": "Living room TV", "trusted": True})
    label: Annotated[Optional[Annotated[str, Field(min_length=1, max_length=30)]],
                     BeforeValidator(lambda v: v.strip() if isinstance(v, str) else v)] = None
    trusted: Optional[bool] = None


# ---------- responses ----------

class HealthOut(Api):
    model_config = example({"status": "ok", "version": "1.1.0", "hubName": "LAN Scanner Hub", "uptimeSeconds": 125})
    status: Literal["ok"] = "ok"
    version: str
    hub_name: str
    uptime_seconds: int


class PairOut(Api):
    model_config = example({"token": "vZ3k…", "hubName": "LAN Scanner Hub"})
    token: str
    hub_name: str


class DeviceOut(Api):
    model_config = ConfigDict(from_attributes=True, **example(_DEVICE))
    id: int
    key: str
    name: str
    label: Optional[str]
    ip: str
    mac: Optional[str]
    hostname: Optional[str]
    vendor: Optional[str]
    type: DeviceType
    online: bool
    trusted: bool
    is_new: bool
    is_gateway: bool
    open_ports: list[int]
    latency_ms: Optional[float]
    first_seen: UtcOut
    last_seen: UtcOut
    network: str


class DeviceStats(Api):
    uptime_percent: float
    scans_seen: int
    scans_total: int
    avg_latency_ms: Optional[float]


class DeviceDetailOut(DeviceOut):
    model_config = example({**_DEVICE, "stats": _UPTIME})
    stats: DeviceStats


class EventOut(Api):
    model_config = ConfigDict(from_attributes=True, **example(_EVENT))
    id: int
    type: EventType
    at: UtcOut
    device_id: int
    device_name: str
    detail: str
    client_name: str


class ScanSummary(Api):
    hosts: int
    new: int
    joined: int
    left: int
    ip_changed: int
    online: int
    baseline: bool


class ScanResultOut(Api):
    model_config = example({"scanId": 12, "summary": _SUMMARY, "events": [_EVENT]})
    scan_id: int
    summary: ScanSummary
    events: list[EventOut]


class ScanOut(Api):
    model_config = ConfigDict(from_attributes=True, **example(_SCAN))
    id: int
    ssid: str
    cidr: str
    gateway_ip: Optional[str]
    started_at: UtcOut
    finished_at: UtcOut
    client_name: str
    host_count: int


class SightingOut(Api):
    device_id: int
    device_name: str
    ip: str
    latency_ms: Optional[float]
    open_ports: list[int]


class ScanDetailOut(ScanOut):
    model_config = example({**_SCAN, "sightings": [
        {"deviceId": 7, "deviceName": "Galaxy-A54", "ip": "192.168.1.31", "latencyMs": 18.4, "openPorts": []}]})
    sightings: list[SightingOut]


class TimelinePoint(Api):
    scan_id: int
    at: UtcOut
    online: bool
    ip: Optional[str]
    latency_ms: Optional[float]


class TimelineOut(Api):
    model_config = example({"deviceId": 7, "uptimePercent": 100.0, "points": [
        {"scanId": 12, "at": "2026-12-23T09:00:12Z", "online": True, "ip": "192.168.1.31", "latencyMs": 18.4}],
        "events": [_EVENT]})
    device_id: int
    uptime_percent: float
    points: list[TimelinePoint]
    events: list[EventOut]


class NodeOut(Api):
    model_config = ConfigDict(from_attributes=True)
    id: int
    key: str
    name: str
    ip: str
    type: DeviceType
    online: bool
    trusted: bool
    is_new: bool
    is_gateway: bool
    latency_ms: Optional[float]


class LinkOut(Api):
    source: int
    target: int
    latency_ms: Optional[float]
    online: bool


class TopologyOut(Api):
    model_config = example({"nodes": _NODES, "links": [{"source": 1, "target": 7, "latencyMs": 18.4, "online": True}]})
    nodes: list[NodeOut]
    links: list[LinkOut]


class VendorOut(Api):
    model_config = example({"mac": "50:C7:BF:12:34:56", "vendor": "TP-Link", "private": False})
    mac: str
    vendor: Optional[str]
    private: bool


class StatsOut(Api):
    model_config = example({"total": 14, "online": 11, "offline": 3, "newToday": 1, "untrusted": 1,
                            "uptimePercent": 88.2, "scans": 33, "lastScanAt": "2026-12-23T09:00:12Z",
                            "byType": {"router": 1, "phone": 4, "computer": 3, "tv": 2, "printer": 1, "iot": 2, "unknown": 1}})
    total: int
    online: int
    offline: int
    new_today: int
    untrusted: int
    uptime_percent: float
    scans: int
    last_scan_at: Optional[UtcOut]
    by_type: dict[DeviceType, int]


class ErrorOut(BaseModel):
    detail: str


def event_message(event: models.Event, device: Optional[models.Device]) -> dict:
    """What a phone receives on the WebSocket: the event, plus the device as it is now."""
    message = EventOut.model_validate(event).model_dump(mode="json", by_alias=True)
    message["device"] = device and DeviceOut.model_validate(device).model_dump(mode="json", by_alias=True)
    return message
