"""Who made this device? The first 3 bytes of a MAC belong to a maker. Same table as the app."""
from functools import lru_cache
from pathlib import Path

from .identity import normalize_mac

OUI_FILE = Path(__file__).resolve().parents[3] / "assets" / "oui.csv"


@lru_cache(maxsize=1)
def _table() -> dict[str, str]:
    lines = OUI_FILE.read_text(encoding="utf-8").splitlines()
    return {line[:6]: line[7:].strip() for line in lines if line[6:7] == ","}


def is_private(mac: str) -> bool:
    """Phones invent a random MAC for each Wi-Fi: a bit in the first byte says so. No maker then."""
    return bool(int(mac[:2], 16) & 0x02)


def vendor_for(mac: str) -> str | None:
    mac = normalize_mac(mac)
    return None if is_private(mac) else _table().get(mac.replace(":", "")[:6])
