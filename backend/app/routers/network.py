"""The network as a whole: events, map, makers, dashboard."""
from typing import Annotated, Optional

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlmodel import Session, col, select

from ..db import get_session
from ..models import Device, Event, Scan
from ..schemas import ErrorOut, EventOut, EventType, StatsOut, TopologyOut, UtcIn, VendorOut
from ..services.identity import normalize_mac
from ..services.stats import dashboard, start_of_today
from ..services.topology import build_topology
from ..services.vendors import is_private, vendor_for

router = APIRouter(tags=["Network"])


@router.get("/events", response_model=list[EventOut], summary="What happened, newest first")
def events(since: Annotated[Optional[UtcIn], Query(description="Only events after this ISO time")] = None,
           type: Optional[EventType] = None, limit: Annotated[int, Query(ge=1, le=500)] = 100,
           session: Session = Depends(get_session)):
    query = select(Event).order_by(col(Event.at).desc(), col(Event.id).desc()).limit(limit)
    if since is not None:
        query = query.where(Event.at > since)
    if type is not None:
        query = query.where(Event.type == type.value)
    return session.exec(query).all()


@router.get("/topology", response_model=TopologyOut, summary="Nodes and links of the 3D map")
def topology(session: Session = Depends(get_session)):
    """The network of the most recent scan: a hub that moved between two Wi-Fi shows only one at a time."""
    current = select(Scan.cidr).order_by(col(Scan.at).desc(), col(Scan.id).desc()).limit(1).scalar_subquery()
    return build_topology(list(session.exec(select(Device).where(Device.network == current).order_by(col(Device.id)))))


@router.get("/vendors/{mac}", response_model=VendorOut, summary="Who made this device?",
            responses={422: {"model": ErrorOut, "description": "Not a MAC address"}})
def vendor(mac: str):
    try:
        mac = normalize_mac(mac)
    except ValueError as e:
        raise HTTPException(422, str(e))
    return VendorOut(mac=mac, vendor=vendor_for(mac), private=is_private(mac))


@router.get("/stats", response_model=StatsOut, summary="The numbers of the dashboard")
def stats(session: Session = Depends(get_session)):
    return dashboard(session, start_of_today())
