"""Is a device online? Phones and smart objects sleep, so one missed scan proves nothing."""

MISS_LIMIT = 2  # missed scans in a row before a device is offline


def after_scan(online: bool, missed: int, seen: bool) -> tuple[bool, int]:
    """The new (online, missed) of a device after one scan."""
    if seen:
        return True, 0
    if not online:
        return False, missed
    missed += 1
    return missed < MISS_LIMIT, missed


def replay(seen_in_scans: list[bool]) -> list[bool]:
    """Plays the rule again over past scans: was the device online at each of them?"""
    online, missed, history = False, 0, []
    for seen in seen_in_scans:
        online, missed = after_scan(online, missed, seen)
        history.append(online)
    return history


def uptime_percent(history: list[bool]) -> float:
    return round(100 * sum(history) / len(history), 1) if history else 0.0
