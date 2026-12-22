"""Devices: list, read, rename, trust, forget."""
from typing import Annotated, Optional

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, Request, Response
from sqlmodel import Session, col, delete, or_, select

from ..db import get_session, utc_now, write_lock
from ..models import Client, Device, Event, Sighting
from ..schemas import DeviceDetailOut, DeviceOut, DevicePatch, DeviceType, ErrorOut, TimelineOut, TimelinePoint, event_message
from ..security import current_client
from ..services.ingest import update_device
from ..services.stats import device_history, device_stats
from .scans import Id

router = APIRouter(prefix="/devices", tags=["Devices"])
_404 = {404: {"model": ErrorOut}}


def _get(session: Session, device_id: int) -> Device:
    device = session.get(Device, device_id)
    if device is None:
        raise HTTPException(404, "Device not found")
    return device


@router.get("", response_model=list[DeviceOut], summary="All devices, with filters")
def search(online: Optional[bool] = None, trusted: Optional[bool] = None, type: Optional[DeviceType] = None,
           q: Annotated[Optional[str], Query(max_length=60, description="Text in the name, IP, MAC or maker")] = None,
           session: Session = Depends(get_session)):
    query = select(Device).order_by(col(Device.online).desc(), col(Device.id))
    if online is not None:
        query = query.where(Device.online == online)
    if trusted is not None:
        query = query.where(Device.trusted == trusted)
    if type is not None:
        query = query.where(Device.type == type.value)
    if q and q.strip():
        fields = (Device.label, Device.hostname, Device.vendor, Device.ip, Device.mac)
        query = query.where(or_(*(col(f).icontains(q.strip(), autoescape=True) for f in fields)))
    return session.exec(query).all()


@router.get("/{device_id}", response_model=DeviceDetailOut, summary="One device and its statistics", responses=_404)
def one(device_id: Id, session: Session = Depends(get_session)):
    device = _get(session, device_id)
    fields = {name: getattr(device, name) for name in DeviceOut.model_fields}
    return DeviceDetailOut(**fields, stats=device_stats(device_history(session, device)))


@router.patch("/{device_id}", response_model=DeviceOut, summary="Rename or trust a device", responses=_404)
def update(device_id: Id, body: DevicePatch, request: Request, background: BackgroundTasks,
           client: Client = Depends(current_client), session: Session = Depends(get_session)):
    with write_lock:
        device = _get(session, device_id)
        events = update_device(session, device, body.label, body.trusted, client.name, utc_now())
    background.add_task(request.app.state.live.broadcast, [event_message(e, d) for e, d in events])
    return device


@router.delete("/{device_id}", status_code=204, summary="Forget a device and its history", responses=_404)
def forget(device_id: Id, session: Session = Depends(get_session)):
    with write_lock:
        device = _get(session, device_id)
        session.exec(delete(Event).where(col(Event.device_id) == device_id))
        session.exec(delete(Sighting).where(col(Sighting.device_id) == device_id))
        session.delete(device)
        session.commit()
    return Response(status_code=204)


@router.get("/{device_id}/timeline", response_model=TimelineOut, summary="When was it here?", responses=_404)
def timeline(device_id: Id, session: Session = Depends(get_session)):
    history = device_history(session, _get(session, device_id))
    events = session.exec(select(Event).where(Event.device_id == device_id)
                          .order_by(col(Event.at).desc(), col(Event.id).desc()).limit(500)).all()
    points = [TimelinePoint(scan_id=scan.id, at=scan.at, online=online, ip=s.ip if s else None,
                            latency_ms=s.latency_ms if s else None) for scan, s, online in history]
    return {"device_id": device_id, "uptime_percent": device_stats(history)["uptime_percent"], "points": points,
            "events": events}
