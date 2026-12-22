"""Opens the SQLite file and gives one session per request."""
from datetime import datetime, timezone
from threading import Lock

from fastapi import Request
from sqlalchemy import Engine, event
from sqlmodel import Session, SQLModel, create_engine

from . import models  # noqa: F401  (registers the tables)

# One writer at a time: two phones uploading together must not both create the same device.
# shortcut: only works inside one process, move to a database lock before running several workers.
write_lock = Lock()


def open_engine(path: str) -> Engine:
    engine = create_engine(f"sqlite:///{path}", connect_args={"check_same_thread": False})

    @event.listens_for(engine, "connect")
    def _pragmas(connection, _record):
        connection.execute("PRAGMA foreign_keys=ON")
        connection.execute("PRAGMA journal_mode=WAL")  # readers do not wait for the writer

    SQLModel.metadata.create_all(engine)
    return engine


def open_session(engine: Engine) -> Session:
    return Session(engine, expire_on_commit=False)


def get_session(request: Request):
    with open_session(request.app.state.engine) as session:
        yield session


def utc_now() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)
