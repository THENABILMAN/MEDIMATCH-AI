"""Chat between a patient and a doctor's chamber desk."""

from datetime import datetime

from fastapi import APIRouter, Depends, Query, status
from postgrest import SyncPostgrestClient

from app.api.deps import get_current_user, get_user_db, require_chamber, require_patient
from app.schemas.chamber import DeskMessage, DeskThread, MessageCreate, ThreadOpen
from app.schemas.common import UuidStr
from app.schemas.profile import UserMeResponse
from app.schemas.record import UnreadCount
from app.services import desk_service

router = APIRouter(prefix="/desk", tags=["Chamber chat"])


@router.get("/threads", response_model=list[DeskThread], summary="Your chats with chambers")
def my_threads(
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[DeskThread]:
    return desk_service.patient_threads(current_user, db)


@router.get("/unread", response_model=UnreadCount, summary="Chats with something new for you")
def my_unread(
    current_user: UserMeResponse = Depends(require_patient),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> UnreadCount:
    return UnreadCount(unread=desk_service.unread_for_patient(current_user, db))


@router.post(
    "/threads",
    response_model=DeskThread,
    status_code=status.HTTP_201_CREATED,
    summary="Open your chat with a doctor's chamber",
)
def open_thread(
    payload: ThreadOpen,
    current_user: UserMeResponse = Depends(require_patient),
) -> DeskThread:
    return desk_service.open_thread(current_user, payload.doctor_id)


@router.get(
    "/inbox/{doctor_id}",
    response_model=list[DeskThread],
    summary="A chamber's chats with patients, newest first",
)
def inbox(
    doctor_id: UuidStr,
    current_user: UserMeResponse = Depends(require_chamber),
    db: SyncPostgrestClient = Depends(get_user_db),
) -> list[DeskThread]:
    return desk_service.desk_threads(current_user, doctor_id, db)


@router.get(
    "/threads/{thread_id}/messages",
    response_model=list[DeskMessage],
    summary="A chat's messages, oldest first. Pass after to get only new ones",
)
def thread_messages(
    thread_id: UuidStr,
    after: datetime | None = Query(default=None),
    current_user: UserMeResponse = Depends(get_current_user),
) -> list[DeskMessage]:
    return desk_service.messages(current_user, thread_id, after)


@router.post(
    "/threads/{thread_id}/messages",
    response_model=DeskMessage,
    status_code=status.HTTP_201_CREATED,
    summary="Send a message",
)
def send_message(
    thread_id: UuidStr,
    payload: MessageCreate,
    current_user: UserMeResponse = Depends(get_current_user),
) -> DeskMessage:
    return desk_service.send(current_user, thread_id, payload.body)
