"""Pairing: a phone proves it can read the hub's screen (6-digit code) and gets a secret token."""
import hashlib
import secrets
import time
from threading import Lock

MAX_WRONG = 5  # wrong codes per minute and per phone: guessing 1 000 000 codes would take months
WINDOW_SECONDS = 60


def new_token() -> str:
    return secrets.token_urlsafe(32)


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


class TooManyAttempts(Exception):
    pass


class PairingGuard:
    """Checks the code and slows down anyone who tries many."""

    def __init__(self, code: str, clock=time.monotonic):
        self._code = code.encode()
        self._clock = clock
        self._wrong: dict[str, list[float]] = {}
        self._lock = Lock()

    def check(self, code: str, ip: str) -> bool:
        with self._lock:
            now = self._clock()
            # Old mistakes are forgotten, for every address, so this dict cannot grow forever.
            self._wrong = {a: r for a, t in self._wrong.items() if (r := [x for x in t if now - x < WINDOW_SECONDS])}
            if len(self._wrong.get(ip, [])) >= MAX_WRONG:
                raise TooManyAttempts
            if secrets.compare_digest(code.encode(), self._code):  # same duration, right or wrong
                self._wrong.pop(ip, None)
                return True
            self._wrong.setdefault(ip, []).append(now)
            return False
