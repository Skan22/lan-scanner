"""`python -m app`: starts the hub and prints how to pair a phone."""
import socket
import sys

import uvicorn

from .config import Settings
from .main import API, create_app


def lan_addresses() -> list[str]:
    """The addresses a phone can use. The first one is the network used to go out (usually the Wi-Fi)."""
    found = []
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("192.0.2.1", 9))  # sends nothing: only asks the system which address it would use
            found.append(s.getsockname()[0])
        except OSError:
            pass  # no network
    try:
        found += socket.gethostbyname_ex(socket.gethostname())[2]
    except OSError:
        pass
    return [ip for ip in dict.fromkeys(found) if not ip.startswith(("127.", "169.254."))]


def main() -> None:
    settings = Settings()
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    urls = [f"http://{ip}:{settings.port}" for ip in lan_addresses()] or [f"http://localhost:{settings.port}"]
    print("=" * 56)
    print(f"  {settings.hub_name}")
    for i, url in enumerate(urls):
        print(f"  {'Hub URL:' if i == 0 else '     or:'}      {url}")
    print(f"  Pairing code: {settings.pairing_code}")
    print(f"  API docs:     {urls[0]}/docs   (API: {API})")
    print("  The phone must be on the same Wi-Fi. Stop with Ctrl+C.")
    print("=" * 56, flush=True)
    # Warnings only: uvicorn writes the WebSocket URL at "info", and that URL contains the token.
    uvicorn.run(create_app(settings), host="0.0.0.0", port=settings.port, access_log=False, log_level="warning")


if __name__ == "__main__":
    main()
