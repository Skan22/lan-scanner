"""What changed between two scans? Pure: the same input always gives the same changes."""


def diff(before: dict, after: dict, known: set, baseline: bool = False) -> list[tuple]:
    """`before` and `after` map a device key → its IP, for the devices online.

    `known` = every key ever stored. On the first scan of a network (`baseline`) nothing is an
    event: those devices are simply "the network".
    Returns a list of (event type, device key, detail).
    """
    if baseline:
        return []
    changes = []
    for key, ip in after.items():
        if key not in known:
            changes.append(("newDevice", key, ip))
        elif key not in before:
            changes.append(("joined", key, ip))
        elif before[key] != ip:
            changes.append(("ipChanged", key, f"{before[key]} → {ip}"))
    changes += [("left", key, ip) for key, ip in before.items() if key not in after]
    return changes
