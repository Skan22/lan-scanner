"""Scans: a phone uploads what it found."""
from typing import Annotated

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Path, Query, Request
from sqlmodel import Session, col, select

from ..db import get_session, utc_now, write_lock
from ..models import Client, Device, Scan, Sighting
from ..schemas import ErrorOut, EventOut, ScanDetailOut, ScanIn, ScanOut, ScanResultOut, SightingOut, event_message
from ..security import current_client
from ..services.ingest import ingest_scan

router = APIRouter(prefix="/scans", tags=["Scans"])
Id = Annotated[int, Path(ge=1, le=2**63 - 1)]  # the largest number SQLite can store


@router.post("", status_code=201, response_model=ScanResultOut, summary="Upload a scan and get what changed")
def upload(body: ScanIn, request: Request, background: BackgroundTasks, client: Client = Depends(current_client),
           session: Session = Depends(get_session)):
    with write_lock:
        scan, events = ingest_scan(session, client, body, utc_now())
    background.add_task(request.app.state.live.broadcast, [event_message(e, d) for e, d in events])
    return ScanResultOut(scan_id=scan.id, summary=scan.summary, events=[EventOut.model_validate(e) for e, _ in events])


@router.get("", response_model=list[ScanOut], summary="Recent scans, newest first")
def recent(limit: Annotated[int, Query(ge=1, le=500)] = 50, session: Session = Depends(get_session)):
    return session.exec(select(Scan).order_by(col(Scan.at).desc(), col(Scan.id).desc()).limit(limit)).all()


@router.get("/{scan_id}", response_model=ScanDetailOut, summary="One scan and the devices it saw",
            responses={404: {"model": ErrorOut}})
def one(scan_id: Id, session: Session = Depends(get_session)):
    scan = session.get(Scan, scan_id)
    if scan is None:
        raise HTTPException(404, "Scan not found")
    rows = session.exec(select(Sighting, Device).join(Device).where(Sighting.scan_id == scan_id).order_by(col(Device.id)))
    sightings = [SightingOut(device_id=d.id, device_name=d.name, ip=s.ip, latency_ms=s.latency_ms,
                             open_ports=s.open_ports) for s, d in rows]
    return ScanDetailOut(**ScanOut.model_validate(scan).model_dump(exclude={"started_at", "finished_at"}),
                         started_at=scan.started_at, finished_at=scan.finished_at, sightings=sightings)
