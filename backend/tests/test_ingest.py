"""The rules together, through the API: what happens when phones upload scans."""
from concurrent.futures import ThreadPoolExecutor

import pytest
from sqlmodel import select

from app.db import open_session
from app.models import Device, Scan
from app.services import ingest

from .conftest import PHONE, ROUTER, TV


def kinds(result):
    return [e["type"] for e in result["events"]]


def test_first_scan_is_a_trusted_baseline(phone):
    r = phone.scan(0, ROUTER, TV)
    assert r["events"] == []
    assert r["summary"] == {"hosts": 2, "new": 0, "joined": 0, "left": 0, "ipChanged": 0, "online": 2, "baseline": True}
    assert all(d["trusted"] and not d["isNew"] and d["online"] for d in phone.get("/devices"))


def test_new_device_then_offline_after_two_misses_then_back(phone):
    phone.scan(0, ROUTER, TV)
    r = phone.scan(1, ROUTER, TV, PHONE)
    assert kinds(r) == ["newDevice"] and r["events"][0]["deviceName"] == "Galaxy-A54"
    assert r["events"][0]["at"] == "2026-12-01T10:01:12Z"
    galaxy = phone.device("Galaxy-A54")
    assert galaxy["isNew"] and not galaxy["trusted"]

    assert kinds(phone.scan(2, ROUTER, TV)) == []
    assert phone.device("Galaxy-A54")["online"]
    assert kinds(phone.scan(3, ROUTER, TV)) == ["left"]
    assert not phone.device("Galaxy-A54")["online"]
    assert kinds(phone.scan(4, ROUTER, TV)) == []
    assert kinds(phone.scan(5, ROUTER, TV, PHONE)) == ["joined"]


def test_ip_change_keeps_the_device(phone):
    phone.scan(0, ROUTER, TV)
    r = phone.scan(1, ROUTER, {**TV, "ip": "192.168.1.12"})
    assert kinds(r) == ["ipChanged"] and r["events"][0]["detail"] == "192.168.1.10 → 192.168.1.12"
    assert len(phone.get("/devices")) == 2


def test_lost_name_on_the_same_ip_is_not_a_new_device(phone):
    phone.scan(0, ROUTER, TV)
    assert kinds(phone.scan(1, ROUTER, {"ip": TV["ip"]})) == []
    tv = phone.device("Samsung-TV")  # and it forgets nothing
    assert tv["openPorts"] == [8008] and tv["latencyMs"] == 10


def test_two_phones_share_one_history(phone, phone_b):
    phone.scan(0, ROUTER, TV)
    r = phone_b.scan(1, ROUTER, TV, PHONE)
    assert r["summary"]["new"] == 1 and r["events"][0]["clientName"] == "Phone B"
    assert kinds(phone.scan(2, ROUTER, TV, PHONE)) == []
    assert len(phone.get("/devices")) == 3


def test_another_network_touches_nothing_here(phone):
    phone.scan(0, ROUTER, TV)
    for minute in (1, 2, 3):
        r = phone.scan(minute, {"ip": "10.0.0.1", "hostname": "Samsung-TV"}, cidr="10.0.0.0/24", gateway=None)
        assert r["events"] == []
    assert phone.get("/scans/2")["sightings"][0]["deviceId"] == 3  # same hostname, but its own device
    assert all(d["online"] for d in phone.get("/devices"))


def test_same_upload_twice_changes_nothing(phone, phone_b):
    phone.scan(0, ROUTER)
    first = phone.scan(1, ROUTER, TV)
    again = phone.scan(1, ROUTER)
    assert again == {"scanId": first["scanId"], "summary": first["summary"], "events": []}
    assert len(phone.get("/scans")) == 2
    assert phone_b.scan(1, ROUTER, TV)["scanId"] != first["scanId"]  # another phone, another scan


def test_late_scan_is_history_only(phone, phone_b):
    phone.scan(0, ROUTER, TV)
    phone.scan(10, ROUTER, TV)
    before = phone.get("/devices")
    r = phone_b.scan(5, ROUTER, {**TV, "ip": "192.168.1.99"}, PHONE)
    assert r["events"] == [] and r["summary"]["online"] == 2
    assert phone.get("/events") == []
    devices = phone.get("/devices")
    assert devices[:2] == before
    assert devices[2]["name"] == "Galaxy-A54" and not devices[2]["online"] and devices[2]["isNew"]
    assert len(phone.get(f"/scans/{r['scanId']}")["sightings"]) == 3
    assert kinds(phone.scan(11, ROUTER, TV, PHONE)) == ["joined"]


def test_late_scan_moves_first_seen_back(phone, phone_b):
    phone.scan(10, ROUTER)
    phone.scan(20, ROUTER, TV)
    phone_b.scan(15, ROUTER, TV)
    assert phone.device("Samsung-TV")["firstSeen"] == "2026-12-01T10:15:12Z"


def test_phone_with_a_clock_in_the_future_does_not_block_the_others(phone, phone_b):
    body = {"ssid": "x", "cidr": "192.168.1.0/24", "startedAt": "2099-01-01T00:00:00Z", "finishedAt": "2099-01-01T00:00:10Z",
            "hosts": [ROUTER]}
    assert phone.call("POST", "/scans", json=body).status_code == 201
    assert phone.get("/scans")[0]["finishedAt"].startswith("2099")
    assert not phone.get("/devices")[0]["lastSeen"].startswith("2099")


def test_gateway_and_vendor(phone):
    phone.scan(0, {**ROUTER, "hostname": None}, TV)
    router = phone.get("/devices")[0]
    assert (router["type"], router["isGateway"], router["vendor"]) == ("router", True, "Tp-Link Technologies")
    # A new box replaces the old one: only one gateway per network.
    phone.scan(1, {"ip": "192.168.1.1", "mac": "A4:6C:24:F2:BB:BE"}, TV)
    assert [d["vendor"] for d in phone.get("/devices") if d["isGateway"]] == ["Huawei Technologies"]


def test_mac_and_cidr_are_normalised(phone):
    phone.scan(0, {**ROUTER, "mac": "50-c7-bf-12-34-56"}, cidr="192.168.1.57/24")
    d = phone.get("/devices")[0]
    assert d["key"] == "mac:50:C7:BF:12:34:56" and d["network"] == "192.168.1.0/24"


def test_empty_hostnames_are_not_an_identity(phone):
    phone.scan(0, {"ip": "192.168.1.2", "hostname": ""}, {"ip": "192.168.1.3", "hostname": " ", "mac": ""})
    assert [d["key"] for d in phone.get("/devices")] == ["ip:192.168.1.2", "ip:192.168.1.3"]


def test_two_phones_at_once_create_each_device_once(app, phone, phone_b):
    hosts = [{"ip": f"192.168.1.{i}"} for i in range(1, 60)]
    phone.scan(0, ROUTER)
    with ThreadPoolExecutor(8) as pool:
        jobs = [pool.submit(p.scan, m, *hosts) for m in range(1, 5) for p in (phone, phone_b)]
        new = sum(j.result()["summary"]["new"] for j in jobs)
    with open_session(app.state.engine) as s:
        assert len(s.exec(select(Device)).all()) == 60  # .1 has no MAC here, so it is not the router
        assert len(s.exec(select(Scan)).all()) == 9
    assert 0 < new <= 59


def test_a_failure_in_the_middle_saves_nothing(app, phone, monkeypatch):
    phone.scan(0, ROUTER)

    def broken(**_):
        raise RuntimeError("disk full")

    monkeypatch.setattr(ingest, "Event", broken)
    with pytest.raises(RuntimeError):
        phone.scan(1, ROUTER, TV)
    monkeypatch.undo()
    assert len(phone.get("/devices")) == 1 and len(phone.get("/scans")) == 1
    assert kinds(phone.scan(1, ROUTER, TV)) == ["newDevice"]  # the phone can send it again
