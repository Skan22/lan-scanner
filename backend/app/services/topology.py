"""The graph behind the 3D map: a star with the router in the middle of each network."""

VIRTUAL_ROUTER = {"id": 0, "key": "virtual:router", "name": "Router", "ip": "", "type": "router", "online": True,
                  "trusted": True, "is_new": False, "is_gateway": True, "latency_ms": None}


def build_topology(devices: list) -> dict:
    """Links every device to the router of its network, or to a virtual router when it is unknown."""
    gateways = {d.network: d.id for d in devices if d.is_gateway}
    nodes = list(devices)
    if any(d.network not in gateways for d in devices):
        nodes.insert(0, VIRTUAL_ROUTER)
    links = [
        {"source": gateways.get(d.network, 0), "target": d.id, "latency_ms": d.latency_ms, "online": d.online}
        for d in devices if not d.is_gateway
    ]
    return {"nodes": nodes, "links": links}
