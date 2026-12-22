"""Builds the web application: settings + database + routes."""
import time

from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .config import VERSION, Settings
from .db import open_engine
from .routers import devices, hub, live, network, scans
from .schemas import ErrorOut
from .security import current_client
from .services.pairing import PairingGuard

API = "/api/v1"


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings()
    app = FastAPI(
        title="LAN Scanner Hub",
        version=VERSION,
        description="Your server, your LAN, no cloud. Call **POST /pair** with the code printed at startup, "
                    "then **Authorize** with the token. Live events: WebSocket `/api/v1/ws?token=…`",
    )
    app.state.settings = settings
    app.state.engine = open_engine(settings.db_path)
    app.state.guard = PairingGuard(settings.pairing_code)
    app.state.live = live.LiveConnections()
    app.state.started = time.monotonic()

    # The web demo of the app runs on another origin. No cookies are used, so any origin is safe.
    app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

    app.include_router(hub.router, prefix=API)
    app.include_router(live.router, prefix=API)
    for module in (scans, devices, network):
        app.include_router(module.router, prefix=API, dependencies=[Depends(current_client)],
                           responses={401: {"model": ErrorOut, "description": "Missing or invalid token"}})
    return app
