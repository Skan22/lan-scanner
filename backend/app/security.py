"""Every protected route asks: which paired phone is calling?"""
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlmodel import Session, select

from .db import get_session
from .models import Client
from .services.pairing import hash_token

_bearer = HTTPBearer(auto_error=False, description="The token returned by POST /pair")


def client_for_token(session: Session, token: str) -> Client | None:
    return session.exec(select(Client).where(Client.token_hash == hash_token(token))).first()


def current_client(credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
                   session: Session = Depends(get_session)) -> Client:
    client = client_for_token(session, credentials.credentials) if credentials else None
    if client is None:
        raise HTTPException(401, "Missing or invalid token", headers={"WWW-Authenticate": "Bearer"})
    return client
