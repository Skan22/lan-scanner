"""Live events: the hub pushes, the phones do not have to ask."""
import asyncio

from fastapi import APIRouter, WebSocket, WebSocketDisconnect
from fastapi.concurrency import run_in_threadpool

from ..db import open_session
from ..security import client_for_token

router = APIRouter()
SEND_TIMEOUT = 3  # seconds before a phone that left the Wi-Fi is dropped


class LiveConnections:
    """Every phone listening now."""

    def __init__(self):
        self.sockets: set[WebSocket] = set()

    async def broadcast(self, messages: list[dict]) -> None:
        async def send(socket: WebSocket) -> None:
            try:
                for message in messages:
                    await asyncio.wait_for(socket.send_json(message), SEND_TIMEOUT)
            except Exception:  # whatever went wrong with this phone, the others must get the alert
                self.sockets.discard(socket)

        await asyncio.gather(*(send(s) for s in list(self.sockets)))


@router.websocket("/ws")
async def live(socket: WebSocket, token: str = ""):
    state = socket.app.state

    def known() -> bool:
        with open_session(state.engine) as session:
            return client_for_token(session, token) is not None

    await socket.accept()  # accept first: a refused handshake would hide the 1008 code from the phone
    if not await run_in_threadpool(known):
        await socket.close(1008, "Invalid token")
        return
    try:
        await socket.send_json({"type": "hello", "hubName": state.settings.hub_name})
        state.live.sockets.add(socket)
        while True:
            await socket.receive()
            if socket.client_state.name == "DISCONNECTED":
                break
    except WebSocketDisconnect:
        pass
    finally:
        state.live.sockets.discard(socket)
