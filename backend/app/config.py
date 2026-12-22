"""Settings of the hub. Each one can be changed with an environment variable."""
import os
import secrets
from dataclasses import dataclass, field
from pathlib import Path

VERSION = "1.1.0"
BACKEND_DIR = Path(__file__).resolve().parent.parent


def _pairing_code() -> str:
    # `or`, not a default: an empty PAIRING_CODE must never become an empty password.
    return os.getenv("PAIRING_CODE", "").strip() or f"{secrets.randbelow(1_000_000):06d}"


@dataclass(frozen=True)
class Settings:
    pairing_code: str = field(default_factory=_pairing_code)
    hub_name: str = field(default_factory=lambda: os.getenv("HUB_NAME", "").strip() or "LAN Scanner Hub")
    db_path: str = field(default_factory=lambda: os.getenv("HUB_DB") or str(BACKEND_DIR / "hub.db"))
    port: int = field(default_factory=lambda: int(os.getenv("PORT") or 8000))
