"""Every endpoint: success, no token, bad input."""
import pytest
from starlette.websockets import WebSocketDisconnect

from .conftest import API, CIDR, PHONE, ROUTER, TV

PROTECTED = [("POST", "/scans"), ("GET", "/scans"), ("GET", "/scans/1"), ("GET", "/devices"), ("GET", "/devices/1"),
             ("PATCH", "/devices/1"), ("DELETE", "/devices/1"), ("GET", "/devices/1/timeline"), ("GET", "/events"),
             ("GET", "/topology"), ("GET", "/vendors/F0:D1:A9:12:34:56"), ("GET", "/stats")]


@pytest.fixture
def home(phone):
    """Router + TV, then a new phone."""
    phone.scan(0, ROUTER, TV)
    phone.scan(1, ROUTER, TV, PHONE)
    return phone


@pytest.mark.parametrize("method, path", PROTECTED)
@pytest.mark.parametrize("headers", [{}, {"Authorization": "Bearer wrong"}, {"Authorization": "Basic x"}])
def test_every_route_needs_a_token(http, method, path, headers):
    r = http.request(method, API + path, headers=headers, json={})
    assert r.status_code == 401 and "detail" in r.json()


def test_no_route_was_forgotten(app):
    """Adding a route without a test for its token must fail here."""
    routes = {(m.upper(), p.removeprefix(API)) for p, ms in app.openapi()["paths"].items() for m in ms}
    listed = {(m, p.replace("/1", "/{id}").replace("F0:D1:A9:12:34:56", "{mac}")) for m, p in PROTECTED}
    simple = {(m, p.replace("device_id", "id").replace("scan_id", "id")) for m, p in routes}
    assert simple == listed | {("GET", "/health"), ("POST", "/pair")}


def test_health(http):
    r = http.get(f"{API}/health").json()
    assert r["uptimeSeconds"] >= 0
    assert {k: r[k] for k in ("status", "version", "hubName")} == {"status": "ok", "version": "1.1.0", "hubName": "Test Hub"}


def test_pair(http, app):
    r = http.post(f"{API}/pair", json={"code": "123456", "clientName": " Mahmoud "})
    assert r.status_code == 200 and r.json()["hubName"] == "Test Hub"
    token = r.json()["token"]
    assert http.get(f"{API}/stats", headers={"Authorization": f"Bearer {token}"}).status_code == 200
    raw = app.state.engine.raw_connection()
    assert token not in str(raw.cursor().execute("SELECT * FROM client").fetchall())
    raw.close()


def test_pair_refuses(http):
    assert http.post(f"{API}/pair", json={"code": "123456", "clientName": " "}).status_code == 422
    assert http.post(f"{API}/pair", json={"code": "123456"}).status_code == 422
    codes = [http.post(f"{API}/pair", json={"code": "000000", "clientName": "x"}).status_code for _ in range(6)]
    assert codes == [403] * 5 + [429]
    assert http.post(f"{API}/pair", json={"code": "123456", "clientName": "x"}).status_code == 429


@pytest.mark.parametrize("change", [
    {"cidr": "hello"}, {"cidr": "192.168.1.0/40"}, {"gatewayIp": "1.2.3"}, {"startedAt": "yesterday"},
    {"finishedAt": "2026-11-30T00:00:00Z"}, {"startedAt": "0001-01-01T00:00:00+14:00"}, {"ssid": "x" * 200},
    {"hosts": [{"ip": "999.1.1.1"}]}, {"hosts": [{"ip": "192.168.1.1", "mac": "nope"}]},
    {"hosts": [{"ip": "192.168.1.1", "openPorts": [70000]}]}, {"hosts": [{"ip": "192.168.1.1", "latencyMs": -1}]},
    {"hosts": [{"ip": "192.168.1.1", "hostname": "x" * 200}]}, {"hosts": [{"ip": "192.168.1.1"}] * 1025}, {"hosts": None},
])
def test_scan_bad_input(phone, change):
    body = {"ssid": "x", "cidr": CIDR, "startedAt": "2026-12-01T10:00:00Z", "finishedAt": "2026-12-01T10:00:10Z", "hosts": []}
    assert phone.call("POST", "/scans", json={**body, **change}).status_code == 422
    assert phone.get("/scans") == []


def test_scan_times_are_converted_to_utc(phone):
    body = {"ssid": "x", "cidr": CIDR, "startedAt": "2026-12-01T11:00:00+01:00", "finishedAt": "2026-12-01T11:00:10.5+01:00",
            "hosts": []}
    assert phone.call("POST", "/scans", json=body).status_code == 201
    scan = phone.get("/scans")[0]
    assert (scan["startedAt"], scan["finishedAt"]) == ("2026-12-01T10:00:00Z", "2026-12-01T10:00:10.500000Z")


def test_scans(home):
    scans = home.get("/scans")
    assert [s["id"] for s in scans] == [2, 1]
    assert scans[0] == {"id": 2, "ssid": "Test", "cidr": CIDR, "gatewayIp": "192.168.1.1", "startedAt": "2026-12-01T10:01:00Z",
                        "finishedAt": "2026-12-01T10:01:12Z", "clientName": "Phone A", "hostCount": 3}
    assert len(home.get("/scans", limit=1)) == 1
    assert home.call("GET", "/scans?limit=0").status_code == 422

    one = home.get("/scans/2")
    assert one["hostCount"] == 3
    assert one["sightings"][1] == {"deviceId": 2, "deviceName": "Samsung-TV", "ip": "192.168.1.10", "latencyMs": 10,
                                   "openPorts": [8008]}
    assert home.call("GET", "/scans/99").status_code == 404
    assert home.call("GET", f"/scans/{2**70}").status_code == 422


def test_device_list_and_filters(home):
    names = lambda **f: [d["name"] for d in home.get("/devices", **f)]  # noqa: E731
    assert names() == ["Router", "Samsung-TV", "Galaxy-A54"]
    assert names(trusted=False) == ["Galaxy-A54"]
    assert names(type="tv") == ["Samsung-TV"]
    assert names(q="gala") == ["Galaxy-A54"]
    assert names(q="1.10") == ["Samsung-TV"]
    assert names(q="%") == []
    assert names(online=False) == []
    home.scan(2, ROUTER)
    home.scan(3, ROUTER)
    assert names(online=True) == ["Router"] and len(names(online=False)) == 2
    assert home.call("GET", "/devices?type=fridge").status_code == 422


def test_device_json(home):
    d = home.get("/devices/3")
    stats = d.pop("stats")
    assert d == {"id": 3, "key": "host:galaxy-a54", "name": "Galaxy-A54", "label": None, "ip": "192.168.1.31", "mac": None,
                 "hostname": "Galaxy-A54", "vendor": None, "type": "phone", "online": True, "trusted": False, "isNew": True,
                 "isGateway": False, "openPorts": [], "latencyMs": 30, "firstSeen": "2026-12-01T10:01:12Z",
                 "lastSeen": "2026-12-01T10:01:12Z", "network": CIDR}
    assert stats == {"uptimePercent": 100, "scansSeen": 1, "scansTotal": 1, "avgLatencyMs": 30}
    assert home.call("GET", "/devices/99").status_code == 404


def test_rename_and_trust(home):
    r = home.call("PATCH", "/devices/3", json={"label": "  Nour's phone ", "trusted": True}).json()
    assert (r["name"], r["trusted"], r["isNew"]) == ("Nour's phone", True, False)
    events = home.get("/events")[:2]
    assert {e["type"]: e["detail"] for e in events} == {"renamed": "Galaxy-A54 → Nour's phone", "trustedChanged": "Trusted"}

    home.call("PATCH", "/devices/3", json={"label": "Nour's phone", "trusted": True})
    assert len(home.get("/events")) == 3  # the same values again: no event
    home.scan(2, ROUTER, TV, PHONE)
    assert home.get("/devices/3")["name"] == "Nour's phone"  # a scan never erases the user's name
    # A device of the first day that is no longer trusted is not "new".
    assert home.call("PATCH", "/devices/2", json={"trusted": False}).json()["isNew"] is False


@pytest.mark.parametrize("body", [{"label": ""}, {"label": "   "}, {"label": "x" * 31}, {"trusted": "maybe"}, []])
def test_patch_bad_input(home, body):
    assert home.call("PATCH", "/devices/3", json=body).status_code == 422


def test_patch_unknown_device(home):
    assert home.call("PATCH", "/devices/99", json={"trusted": True}).status_code == 404


def test_delete_forgets_everything(home):
    r = home.call("DELETE", "/devices/3")
    assert r.status_code == 204 and r.content == b""
    assert home.get("/events") == [] and len(home.get("/scans/2")["sightings"]) == 2
    assert home.call("DELETE", "/devices/3").status_code == 404
    assert home.scan(2, ROUTER, TV, PHONE)["summary"]["new"] == 1


def test_timeline(home):
    home.scan(2, ROUTER, TV)
    home.scan(3, ROUTER, TV)
    t = home.get("/devices/3/timeline")
    assert [p["online"] for p in t["points"]] == [True, True, False]
    assert t["points"][0] == {"scanId": 2, "at": "2026-12-01T10:01:12Z", "online": True, "ip": "192.168.1.31", "latencyMs": 30}
    assert t["points"][2]["ip"] is None
    assert t["uptimePercent"] == 66.7 and t["deviceId"] == 3
    assert [e["type"] for e in t["events"]] == ["left", "newDevice"]
    assert home.call("GET", "/devices/99/timeline").status_code == 404


def test_events_filters(home):
    home.scan(2, ROUTER, {**TV, "ip": "192.168.1.12"}, PHONE)
    types = lambda **f: [e["type"] for e in home.get("/events", **f)]  # noqa: E731
    assert types() == ["ipChanged", "newDevice"]
    assert types(limit=1) == ["ipChanged"]
    assert types(type="newDevice") == ["newDevice"]
    assert types(since="2026-12-01T10:01:12Z") == ["ipChanged"]
    assert types(since="2026-12-01T11:01:12+01:00") == ["ipChanged"]
    assert home.call("GET", "/events?since=soon").status_code == 422
    assert home.call("GET", "/events?type=party").status_code == 422


def test_topology(home):
    t = home.get("/topology")
    assert [n["name"] for n in t["nodes"]] == ["Router", "Samsung-TV", "Galaxy-A54"]
    assert set(t["nodes"][0]) == {"id", "key", "name", "ip", "type", "online", "trusted", "isNew", "isGateway", "latencyMs"}
    assert t["links"] == [{"source": 1, "target": 2, "latencyMs": 10, "online": True},
                          {"source": 1, "target": 3, "latencyMs": 30, "online": True}]


def test_topology_without_gateway(phone):
    phone.scan(0, TV, gateway=None)
    t = phone.get("/topology")
    assert (t["nodes"][0]["id"], t["nodes"][0]["name"]) == (0, "Router") and t["links"][0]["source"] == 0


def test_topology_shows_the_network_of_the_last_scan(home):
    home.scan(5, TV, cidr="10.0.0.0/24", gateway=None)
    assert [n["name"] for n in home.get("/topology")["nodes"]] == ["Router", "Samsung-TV"]
    home.scan(6, ROUTER, TV)
    assert len(home.get("/topology")["nodes"]) == 3


def test_vendors(phone):
    assert phone.get("/vendors/f0-d1-a9-12-34-56") == {"mac": "F0:D1:A9:12:34:56", "vendor": "Apple", "private": False}
    assert phone.get("/vendors/F2:D1:A9:12:34:56") == {"mac": "F2:D1:A9:12:34:56", "vendor": None, "private": True}
    assert phone.call("GET", "/vendors/hello").status_code == 422


def test_stats(phone):
    assert phone.get("/stats") == {"total": 0, "online": 0, "offline": 0, "newToday": 0, "untrusted": 0, "uptimePercent": 0,
                                   "scans": 0, "lastScanAt": None, "byType": {}}
    phone.scan(0, ROUTER, TV)
    phone.scan(1, ROUTER, PHONE)
    phone.scan(2, ROUTER, PHONE)
    s = phone.get("/stats")
    assert (s["total"], s["online"], s["offline"], s["untrusted"], s["scans"]) == (3, 2, 1, 1, 3)
    assert s["uptimePercent"] == 88.9  # 100, 66.7 and 100
    assert s["byType"] == {"router": 1, "tv": 1, "phone": 1}
    assert s["lastScanAt"] == "2026-12-01T10:02:12Z" and s["newToday"] == 0  # those scans are old


def test_new_today_does_not_count_the_baseline(phone):
    from datetime import datetime, timedelta, timezone
    now = datetime.now(timezone.utc)
    for minutes, hosts in ((2, [ROUTER]), (1, [ROUTER, TV])):
        at = (now - timedelta(seconds=minutes)).isoformat()
        phone.call("POST", "/scans", json={"ssid": "x", "cidr": CIDR, "startedAt": at, "finishedAt": at, "hosts": hosts})
    assert phone.get("/stats")["newToday"] == 1


def test_websocket_receives_every_event(http, home):
    with http.websocket_connect(f"{API}/ws?token={home.token}") as ws:
        assert ws.receive_json() == {"type": "hello", "hubName": "Test Hub"}
        home.scan(2, ROUTER, TV, PHONE, {"ip": "192.168.1.77"})
        event = ws.receive_json()
        assert event["type"] == "newDevice" and event["device"]["ip"] == "192.168.1.77"
        assert {k: v for k, v in event.items() if k != "device"} == home.get("/events")[0]
        home.call("PATCH", "/devices/3", json={"trusted": True})
        assert ws.receive_json()["type"] == "trustedChanged"


@pytest.mark.parametrize("query", ["", "?token=wrong"])
def test_websocket_refuses_a_bad_token(http, query):
    with http.websocket_connect(f"{API}/ws{query}") as ws, pytest.raises(WebSocketDisconnect) as closed:
        ws.receive_json()
    assert closed.value.code == 1008


def test_a_dead_phone_does_not_stop_the_broadcast(app, http, home):
    class Dead:
        async def send_json(self, _):
            raise RuntimeError("gone")

    dead = Dead()
    with http.websocket_connect(f"{API}/ws?token={home.token}") as ws:
        ws.receive_json()
        app.state.live.sockets.add(dead)
        home.call("PATCH", "/devices/3", json={"trusted": True})
        assert ws.receive_json()["type"] == "trustedChanged"
        home.call("PATCH", "/devices/3", json={"trusted": False})
        ws.receive_json()
        assert dead not in app.state.live.sockets


def test_cors_and_docs(http):
    r = http.options(f"{API}/scans", headers={"Origin": "http://localhost:5000", "Access-Control-Request-Method": "POST",
                                              "Access-Control-Request-Headers": "authorization,content-type"})
    assert r.status_code == 200 and r.headers["access-control-allow-origin"] == "*"
    assert "access-control-allow-credentials" not in r.headers
    assert http.get("/docs").status_code == 200
