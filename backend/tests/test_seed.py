import sys

import pytest

from app import __main__ as cli
from app import seed as seeding
from app.config import Settings
from app.db import open_engine, utc_now

from .conftest import ROUTER, Phone


def test_seed_is_a_believable_network(app, http):
    seeding.seed(app.state.engine)
    phone = Phone(http, "Real phone")
    devices = phone.get("/devices")
    assert len(devices) == 14
    assert {d["type"] for d in devices} == {"router", "phone", "computer", "tv", "printer", "iot", "unknown"}
    assert [d["ip"] for d in devices if d["isNew"]] == ["192.168.1.77"]
    assert {d["name"] for d in devices if not d["online"]} == {"Sarras-MacBook", "Guest-Laptop"}
    stats = phone.get("/stats")
    assert stats["scans"] == seeding.SCANS and stats["untrusted"] == 1 and 50 < stats["uptimePercent"] < 100
    assert {e["type"] for e in phone.get("/events", limit=500)} >= {"newDevice", "joined", "left", "renamed", "trustedChanged"}


def test_seed_never_erases_real_data_by_accident(app, http):
    seeding.seed(app.state.engine)
    seeding.seed(app.state.engine)  # seed over seed is fine
    phone = Phone(http, "Real phone")
    with pytest.raises(seeding.NotSeedData):
        seeding.seed(app.state.engine)
    assert len(phone.get("/devices")) == 14
    phone.scan(0, ROUTER, cidr="10.0.0.0/24")
    seeding.seed(app.state.engine, reset=True)
    assert phone.call("GET", "/devices").status_code == 401  # pairings are erased too


def test_seed_command(tmp_path, monkeypatch, capsys):
    monkeypatch.setenv("HUB_DB", str(tmp_path / "s.db"))
    monkeypatch.setattr(sys, "argv", ["seed"])
    seeding.main()
    assert "14 devices" in capsys.readouterr().out
    engine = open_engine(str(tmp_path / "s.db"))
    with engine.begin() as c:
        c.exec_driver_sql("INSERT INTO client(name, token_hash, created_at, is_seed) VALUES ('Real', 'x', ?, 0)", (str(utc_now()),))
    engine.dispose()
    with pytest.raises(SystemExit, match="Nothing was changed"):
        seeding.main()


def test_start_prints_url_and_code(tmp_path, monkeypatch, capsys):
    for name, value in {"PAIRING_CODE": "654321", "HUB_NAME": "Dar", "HUB_DB": str(tmp_path / "h.db"), "PORT": "8123"}.items():
        monkeypatch.setenv(name, value)
    monkeypatch.setattr(cli, "lan_addresses", lambda: ["192.168.1.5"])
    started = {}
    monkeypatch.setattr(cli.uvicorn, "run", lambda app, **kw: started.update(kw))
    cli.main()
    out = capsys.readouterr().out
    assert "http://192.168.1.5:8123" in out and "654321" in out and "Dar" in out
    assert started == {"host": "0.0.0.0", "port": 8123, "access_log": False, "log_level": "warning"}


def test_code_is_random_with_six_digits_when_not_set(monkeypatch):
    monkeypatch.setenv("PAIRING_CODE", " ")
    code = Settings().pairing_code
    assert len(code) == 6 and code.isdigit()


def test_lan_addresses_skip_loopback():
    assert not [ip for ip in cli.lan_addresses() if ip.startswith("127.")]
