import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app

API = "/api/v1"
CIDR = "192.168.1.0/24"
ROUTER = {"ip": "192.168.1.1", "mac": "50:C7:BF:12:34:56", "hostname": "Router", "openPorts": [53, 80], "latencyMs": 2.5}
TV = {"ip": "192.168.1.10", "hostname": "Samsung-TV", "openPorts": [8008], "latencyMs": 10}
PHONE = {"ip": "192.168.1.31", "hostname": "Galaxy-A54", "latencyMs": 30}


class Phone:
    """A paired phone: sends its token, and builds scans one minute apart."""

    def __init__(self, http: TestClient, name: str):
        self.http = http
        token = http.post(f"{API}/pair", json={"code": "123456", "clientName": name}).json()["token"]
        self.token = token
        self.headers = {"Authorization": f"Bearer {token}"}

    def call(self, method: str, path: str, **kw):
        return self.http.request(method, API + path, headers=self.headers, **kw)

    def get(self, path: str, **params):
        r = self.call("GET", path, params=params)
        assert r.status_code == 200, r.text
        return r.json()

    def scan(self, minute: int, *hosts, cidr=CIDR, gateway="192.168.1.1", expect=201):
        """`minute` = minutes after 10:00 on 2026-12-01."""
        at = f"2026-12-01T{10 + minute // 60}:{minute % 60:02d}"
        r = self.call("POST", "/scans", json={"ssid": "Test", "cidr": cidr, "gatewayIp": gateway, "startedAt": f"{at}:00Z",
                                              "finishedAt": f"{at}:12Z", "hosts": list(hosts)})
        assert r.status_code == expect, r.text
        return r.json()

    def device(self, name: str) -> dict:
        return next(d for d in self.get("/devices") if d["name"] == name)


@pytest.fixture
def app(tmp_path):
    app = create_app(Settings(pairing_code="123456", hub_name="Test Hub", db_path=str(tmp_path / "hub.db")))
    yield app
    app.state.engine.dispose()  # Windows cannot delete an open file


@pytest.fixture
def http(app):
    with TestClient(app) as client:
        yield client


@pytest.fixture
def phone(http):
    return Phone(http, "Phone A")


@pytest.fixture
def phone_b(http):
    return Phone(http, "Phone B")
