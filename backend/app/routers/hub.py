"""Hub: is it alive, and pairing. The only routes that need no token."""
import time

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlmodel import Session

from ..config import VERSION
from ..db import get_session, utc_now, write_lock
from ..models import Client
from ..schemas import ErrorOut, HealthOut, PairIn, PairOut
from ..services.pairing import TooManyAttempts, hash_token, new_token

router = APIRouter(tags=["Hub"])


@router.get("/health", response_model=HealthOut, summary="Is the hub running?")
def health(request: Request):
    state = request.app.state
    return HealthOut(version=VERSION, hub_name=state.settings.hub_name,
                     uptime_seconds=int(time.monotonic() - state.started))


@router.post("/pair", response_model=PairOut, summary="Exchange the 6-digit code for a token",
             responses={403: {"model": ErrorOut, "description": "Wrong code"},
                        429: {"model": ErrorOut, "description": "Too many wrong codes"}})
def pair(body: PairIn, request: Request, session: Session = Depends(get_session)):
    try:
        ok = request.app.state.guard.check(body.code, request.client.host if request.client else "?")
    except TooManyAttempts:
        raise HTTPException(429, "Too many wrong codes, wait a minute", headers={"Retry-After": "60"})
    if not ok:
        raise HTTPException(403, "Wrong pairing code")
    token = new_token()
    with write_lock:
        session.add(Client(name=body.client_name, token_hash=hash_token(token), created_at=utc_now()))
        session.commit()
    return PairOut(token=token, hub_name=request.app.state.settings.hub_name)
