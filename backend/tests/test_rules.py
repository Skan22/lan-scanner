"""The business rules alone, without the network or the database."""
from types import SimpleNamespace as Obj

import pytest

from app.services import presence
from app.services.classify import classify
from app.services.diff import diff
from app.services.identity import key_for, match_hosts, normalize_mac
from app.services.pairing import PairingGuard, TooManyAttempts
from app.services.topology import build_topology
from app.services.vendors import is_private, vendor_for


def test_identity_mac_then_hostname_then_ip():
    assert key_for("1.1.1.1", "AA:BB:CC:DD:EE:FF", "tv") == "mac:AA:BB:CC:DD:EE:FF"
    assert key_for("1.1.1.1", None, "Samsung-TV") == "host:samsung-tv"
    assert key_for("1.1.1.1", None, None) == "ip:1.1.1.1"


@pytest.mark.parametrize("mac", ["f0:d1:a9:12:34:56", "F0-D1-A9-12-34-56", "f0d1a9123456"])
def test_mac_is_normalised(mac):
    assert normalize_mac(mac) == "F0:D1:A9:12:34:56"


@pytest.mark.parametrize("mac", ["", "hello", "F0:D1:A9:12:34", "F0:D1-A9:12:34:56", "F0:D1:A9:12:34:5G", "F0:D1:A9:12:34:56\n"])
def test_bad_mac(mac):
    with pytest.raises(ValueError):
        normalize_mac(mac)


def _host(ip, mac=None, hostname=None):
    return Obj(ip=ip, mac=mac, hostname=hostname)


def test_match_same_ip_without_mac_is_the_same_device():
    tv = Obj(key="host:tv", ip="1.1.1.2", mac=None)
    pc = Obj(key="mac:X", ip="1.1.1.3", mac="X")
    pairs = match_hosts([_host("1.1.1.2"), _host("1.1.1.3"), _host("1.1.1.4")], [tv, pc])
    assert pairs == [("host:tv", tv), ("ip:1.1.1.3", None), ("ip:1.1.1.4", None)]  # a device with a MAC is not guessed


def test_match_uses_a_device_only_once():
    tv = Obj(key="host:tv", ip="1.1.1.2", mac=None)
    pairs = match_hosts([_host("1.1.1.9", hostname="tv"), _host("1.1.1.2")], [tv])
    assert pairs == [("host:tv", tv), ("ip:1.1.1.2", None)]


def test_offline_only_after_two_misses_in_a_row():
    assert presence.after_scan(True, 0, seen=False) == (True, 1)
    assert presence.after_scan(True, 1, seen=False) == (False, 2)
    assert presence.after_scan(True, 1, seen=True) == (True, 0)
    assert presence.after_scan(False, 2, seen=False) == (False, 2)
    assert presence.after_scan(False, 2, seen=True) == (True, 0)


def test_replay_and_uptime():
    history = presence.replay([True, False, True, False, False, True])
    assert history == [True, True, True, True, False, True]
    assert presence.uptime_percent(history) == 83.3
    assert presence.uptime_percent([]) == 0


def test_diff():
    before, after = {"a": "1", "b": "2", "c": "3"}, {"a": "1", "b": "9", "d": "4", "e": "5"}
    assert diff(before, after, known={"a", "b", "c", "d"}) == [
        ("ipChanged", "b", "2 → 9"), ("joined", "d", "4"), ("newDevice", "e", "5"), ("left", "c", "3")]
    assert diff({}, after, known=set(), baseline=True) == []


@pytest.mark.parametrize("kind, gateway, hostname, vendor, ports", [
    ("router", True, "DESKTOP-1", None, []),
    ("router", False, "Router (dev.opt)", None, []),
    ("printer", False, "HP-LaserJet", None, []),
    ("printer", False, None, None, [80, 9100]),
    ("tv", False, "Samsung-TV", None, []),
    ("tv", False, None, None, [8009]),
    ("phone", False, "Sarras-iPhone", None, []),
    ("phone", False, None, "Xiaomi Communications Co", []),
    ("phone", False, None, "Apple", [62078]),
    ("computer", False, "DESKTOP-N9RF9JC", None, []),
    ("computer", False, None, "Dell", []),
    ("computer", False, None, None, [445]),
    ("iot", False, "IPCam-Door", None, []),
    ("iot", False, None, "Espressif", [80]),
    ("iot", False, "Office-Camera", None, [445]),  # the name wins over the ports
    ("printer", False, None, "Dell", [9100]),  # the ports win over the maker
    ("unknown", False, None, None, []),
    ("unknown", False, "tvshelf", "Apple", [80]),
])
def test_classify(kind, gateway, hostname, vendor, ports):
    assert classify(gateway, hostname, vendor, ports) == kind


def test_vendor_table():
    assert vendor_for("f0-d1-a9-12-34-56") == "Apple"
    assert vendor_for("F2:D1:A9:12:34:56") is None and is_private("F2:D1:A9:12:34:56")
    assert vendor_for("FC:FF:FF:00:00:00") is None


def _device(id, network="n1", gateway=False):
    return Obj(id=id, network=network, is_gateway=gateway, latency_ms=5, online=True)


def test_topology_star_and_virtual_router():
    graph = build_topology([_device(1, gateway=True), _device(2), _device(3, "n2")])
    assert [(l["source"], l["target"]) for l in graph["links"]] == [(1, 2), (0, 3)]
    assert graph["nodes"][0]["id"] == 0 and len(graph["nodes"]) == 4
    assert len(build_topology([_device(1, gateway=True)])["nodes"]) == 1
    assert build_topology([]) == {"nodes": [], "links": []}


def test_pairing_guard_blocks_then_forgets():
    now = [0.0]
    guard = PairingGuard("123456", clock=lambda: now[0])
    assert guard.check("123456", "a")
    assert [guard.check("é", "a") for _ in range(5)] == [False] * 5
    with pytest.raises(TooManyAttempts):
        guard.check("123456", "a")
    assert guard.check("123456", "b")  # another phone is not punished
    now[0] = 61
    assert guard.check("123456", "a")
