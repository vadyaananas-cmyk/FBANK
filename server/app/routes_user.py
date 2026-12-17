import base64
import binascii
import hashlib
import time
from datetime import datetime, timezone
from uuid import UUID
from fastapi import APIRouter, Depends, Header, HTTPException, Request, Response
from sqlalchemy import select, func, String
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session
from . import APP_VERSION
from .avatars import process_avatar, AvatarError
from .db import get_db
from .deps import current_user
from .models import (User, Account, Transaction, TransferRequest, InviteCode, RegistrationRequest, UserAvatar)
from .ratelimit import hit, count, add, reset
from .schemas import (LoginIn, RegisterIn, ChangePasswordIn, ProfileUpdateIn, AvatarIn, TransferIn)
from .security import hash_password, verify_password, fake_verify, issue_token
from .services import (registration_mode, audit, utcnow, create_user_with_account, username_taken, move_points,
                       get_system_user, get_setting, normalize_invite, RESERVED_USERNAMES)

router = APIRouter(prefix="/v1")


def iso(dt: datetime | None) -> str | None:
    return dt.astimezone(timezone.utc).isoformat() if dt else None


def client_ip(request: Request) -> str:
    return request.client.host if request.client else "unknown"


def user_public(u: User) -> dict:
    return {"id": str(u.id), "username": u.username, "display_name": u.display_name,
            "avatar_version": u.avatar_version}


# ------------------------------------------------------------ статус
@router.get("/system/status")
def status(db: Session = Depends(get_db)):
    """Открытый эндпоинт: приложение вызывает его при запуске, чтобы проверить связь."""
    db.execute(select(1))  # заодно проверяем, что база отвечает
    return {"status": "online", "api_version": APP_VERSION, "currency": "FB", "cash_value": False,
            "server_time": iso(utcnow()), "registration_mode": registration_mode(db)}


# ------------------------------------------------------------ вход и регистрация
@router.post("/auth/login")
def login(data: LoginIn, request: Request, db: Session = Depends(get_db)):
    ip = client_ip(request)
    name = data.username.strip().lower()
    hit(f"login-ip:{ip}", 40, 300)
    if count(f"login-fail:{name}", 900) >= 8:
        raise HTTPException(429, "Too many attempts. Try again later.")
    user = db.scalar(select(User).where(func.lower(User.username) == name))
    if not user or user.role == "system":
        pending = db.scalar(select(RegistrationRequest).where(
            func.lower(RegistrationRequest.username) == name).order_by(RegistrationRequest.created_at.desc()))
        if pending and verify_password(data.password, pending.password_hash):
            if pending.status == "pending":
                raise HTTPException(403, "Your registration request is pending approval")
            if pending.status == "rejected":
                raise HTTPException(403, "Your registration request was rejected")
        else:
            fake_verify(data.password)
        add(f"login-fail:{name}")
        raise HTTPException(401, "Invalid credentials")
    if not verify_password(data.password, user.password_hash):
        add(f"login-fail:{name}")
        raise HTTPException(401, "Invalid credentials")
    if not user.is_active:
        raise HTTPException(403, "Account is disabled")
    reset(f"login-fail:{name}")
    user.last_login_at = utcnow()
    db.commit()
    return {"access_token": issue_token(str(user.id), user.token_version), "token_type": "bearer",
            "user": {**user_public(user), "role": user.role}}


@router.post("/auth/logout")
def logout(user: User = Depends(current_user)):
    return {"ok": True}


@router.post("/auth/register")
def register(data: RegisterIn, request: Request, db: Session = Depends(get_db)):
    hit(f"register-ip:{client_ip(request)}", 20, 600)
    mode = registration_mode(db)
    username = data.username.strip().lower()
    if mode == "closed":
        raise HTTPException(403, "Registration is closed")
    if username in RESERVED_USERNAMES:
        raise HTTPException(409, "Username is already taken")
    if username_taken(db, username):
        raise HTTPException(409, "Username is already taken")

    invite = None
    if data.invite_code and data.invite_code.strip():
        code = normalize_invite(data.invite_code)
        invite = db.scalar(select(InviteCode).where(InviteCode.code == code))
        if (not invite or invite.revoked or invite.uses >= invite.max_uses or invite.expires_at < utcnow()):
            raise HTTPException(400, "Invitation is invalid, expired, or already used")
    elif mode == "invite":
        raise HTTPException(400, "Invitation code is required")

    sysuser = get_system_user(db)
    if invite:
        # Атомарно занимаем одно использование кода, чтобы два человека не прошли по последнему
        from sqlalchemy import update
        res = db.execute(update(InviteCode).where(
            InviteCode.id == invite.id, InviteCode.uses < InviteCode.max_uses, InviteCode.revoked == False  # noqa: E712
        ).values(uses=InviteCode.uses + 1).execution_options(synchronize_session=False))
        if res.rowcount != 1:
            db.rollback()
            raise HTTPException(400, "Invitation is invalid, expired, or already used")
        bonus = invite.initial_balance_minor or int(get_setting(db, "registration_bonus_minor") or 0)
        user, _ = create_user_with_account(db, username, data.display_name, hash_password(data.password),
                                           initial_balance_minor=bonus, grant_comment="Welcome bonus")
        audit(db, sysuser.id, "user_registered", f"user_id={user.id} invite={invite.id}")
        db.commit()
        return {"ok": True, "status": "active", "user_id": str(user.id), "username": user.username}

    # режим «по одобрению» без кода — заявка
    db.add(RegistrationRequest(username=username, display_name=data.display_name.strip(),
                               password_hash=hash_password(data.password), message=data.message.strip()))
    audit(db, sysuser.id, "registration_requested", f"username={username}")
    db.commit()
    return {"ok": True, "status": "pending", "username": username}


# ------------------------------------------------------------ профиль и аватарки
def _me(db: Session, user: User) -> dict:
    return {**user_public(user), "role": user.role, "created_at": iso(user.created_at),
            "last_login_at": iso(user.last_login_at)}


@router.get("/users/me")
def me(db: Session = Depends(get_db), user: User = Depends(current_user)):
    return _me(db, user)


@router.patch("/users/me")
def update_me(data: ProfileUpdateIn, db: Session = Depends(get_db), user: User = Depends(current_user)):
    user.display_name = data.display_name.strip()
    db.commit()
    return _me(db, user)


@router.post("/users/me/password")
def change_password(data: ChangePasswordIn, db: Session = Depends(get_db), user: User = Depends(current_user)):
    if not verify_password(data.old_password, user.password_hash):
        raise HTTPException(400, "Current password is incorrect")
    user.password_hash = hash_password(data.new_password)
    user.token_version += 1  # старые сессии (на других устройствах) перестают работать
    audit(db, user.id, "password_changed", f"user_id={user.id}")
    db.commit()
    return {"ok": True, "access_token": issue_token(str(user.id), user.token_version), "token_type": "bearer"}


@router.put("/users/me/avatar")
def set_avatar(data: AvatarIn, db: Session = Depends(get_db), user: User = Depends(current_user)):
    hit(f"avatar:{user.id}", 20, 600)
    try:
        raw = base64.b64decode(data.image_base64, validate=False)
        webp = process_avatar(raw)
    except (binascii.Error, AvatarError) as exc:
        raise HTTPException(400, str(exc) if isinstance(exc, AvatarError) else "Invalid base64 image")
    row = db.get(UserAvatar, user.id)
    if row:
        row.data, row.updated_at = webp, utcnow()
    else:
        db.add(UserAvatar(user_id=user.id, data=webp))
    # версия = время загрузки: всегда растёт, поэтому кэш клиентов не перепутает старую и новую картинку
    user.avatar_version = max(user.avatar_version + 1, int(time.time()))
    db.commit()
    return {"ok": True, "avatar_version": user.avatar_version}


@router.delete("/users/me/avatar")
def delete_avatar(db: Session = Depends(get_db), user: User = Depends(current_user)):
    row = db.get(UserAvatar, user.id)
    if row:
        db.delete(row)
    user.avatar_version = 0  # 0 = аватарки нет
    db.commit()
    return {"ok": True, "avatar_version": user.avatar_version}


@router.get("/users/{user_id}/avatar")
def get_avatar(user_id: UUID, db: Session = Depends(get_db), _user: User = Depends(current_user)):
    row = db.get(UserAvatar, user_id)
    if not row:
        raise HTTPException(404, "No avatar")
    etag = '"%s"' % hashlib.md5(row.data).hexdigest()
    return Response(content=row.data, media_type="image/webp",
                    headers={"ETag": etag, "Cache-Control": "private, max-age=3600"})


@router.get("/users")
def list_users(db: Session = Depends(get_db), user: User = Depends(current_user), q: str = ""):
    """Каталог участников: аватарки видны всем авторизованным пользователям."""
    query = (select(User, Account).join(Account, Account.user_id == User.id)
             .where(User.is_active == True, User.role != "system", Account.status == "active")  # noqa: E712
             .order_by(User.display_name, User.username).limit(300))
    term = q.strip().lower()
    if term:
        like = f"%{term}%"
        query = query.where((func.lower(User.username).like(like)) | (func.lower(User.display_name).like(like))
                            | (User.id.cast(String).like(like)))
    seen, result = set(), []
    for u, a in db.execute(query).all():
        if u.id in seen:
            continue
        seen.add(u.id)
        result.append({**user_public(u), "account_id": str(a.id), "account_number": a.account_number})
    return result


# ------------------------------------------------------------ счета и переводы
@router.get("/accounts")
def accounts(db: Session = Depends(get_db), user: User = Depends(current_user)):
    rows = db.scalars(select(Account).where(Account.user_id == user.id)).all()
    return [{"id": str(a.id), "account_number": a.account_number, "currency": a.currency,
             "balance_minor": a.balance_minor, "status": a.status} for a in rows]


@router.get("/transactions")
def transactions(db: Session = Depends(get_db), user: User = Depends(current_user), limit: int = 30, offset: int = 0):
    mine = select(Account.id).where(Account.user_id == user.id)
    rows = db.scalars(select(Transaction).where(
        (Transaction.sender_account_id.in_(mine)) | (Transaction.recipient_account_id.in_(mine))
    ).order_by(Transaction.created_at.desc()).limit(min(max(limit, 1), 100)).offset(max(offset, 0))).all()
    my_ids = set(db.scalars(mine).all())
    acc_ids = {t.sender_account_id for t in rows} | {t.recipient_account_id for t in rows}
    accs = {a.id: a for a in db.scalars(select(Account).where(Account.id.in_(acc_ids))).all()} if acc_ids else {}
    users = {u.id: u for u in db.scalars(select(User).where(User.id.in_({a.user_id for a in accs.values()}))).all()} if accs else {}
    out = []
    for t in rows:
        outgoing = t.sender_account_id in my_ids
        other_acc = accs.get(t.recipient_account_id if outgoing else t.sender_account_id)
        other = users.get(other_acc.user_id) if other_acc else None
        if other is None:
            cp = None
        elif other.role == "system":
            cp = {"id": None, "display_name": "FBANK", "username": "fbank", "avatar_version": 0, "system": True}
        else:
            cp = {**user_public(other), "system": False}
        out.append({"id": str(t.id), "sender_account_id": str(t.sender_account_id),
                    "recipient_account_id": str(t.recipient_account_id), "amount_minor": t.amount_minor,
                    "currency": t.currency, "comment": t.comment, "status": t.status,
                    "direction": "out" if outgoing else "in", "counterparty": cp, "created_at": iso(t.created_at)})
    return out


@router.post("/transfers")
def transfer(data: TransferIn, idempotency_key: str = Header(min_length=12, max_length=80),
             db: Session = Depends(get_db), user: User = Depends(current_user)):
    sender = db.scalar(select(Account).where(Account.user_id == user.id, Account.status == "active"))
    if not sender:
        raise HTTPException(400, "No active sender account")
    prior = db.scalar(select(TransferRequest).where(
        TransferRequest.sender_id == user.id, TransferRequest.idempotency_key == idempotency_key))
    if prior:
        tx = db.get(Transaction, prior.transaction_id)
        return {"transaction_id": str(tx.id), "status": tx.status, "replayed": True}
    q = (select(Account).join(User, User.id == Account.user_id)
         .where(Account.status == "active", User.is_active == True, User.role != "system"))  # noqa: E712
    if data.recipient_account_id:
        q = q.where(Account.id == data.recipient_account_id)
    elif data.recipient_user_id:
        q = q.where(Account.user_id == data.recipient_user_id)
    elif data.recipient_account_number:
        q = q.where(Account.account_number == data.recipient_account_number.strip().upper())
    else:
        raise HTTPException(422, "Specify recipient_user_id or recipient_account_number")
    recipient = db.scalar(q)
    if not recipient:
        raise HTTPException(404, "Recipient account not found")
    if sender.id == recipient.id:
        raise HTTPException(400, "Self-transfer is not allowed")
    if sender.currency != recipient.currency or sender.currency != "FB":
        raise HTTPException(400, "Currency mismatch")
    try:
        tx = move_points(db, sender, recipient, data.amount_minor, data.comment)
        db.add(TransferRequest(sender_id=user.id, idempotency_key=idempotency_key, transaction_id=tx.id))
        balance = sender.balance_minor
        db.commit()
        return {"transaction_id": str(tx.id), "status": "completed", "sender_balance_minor": balance}
    except IntegrityError:
        db.rollback()
        existing = db.scalar(select(TransferRequest).where(
            TransferRequest.sender_id == user.id, TransferRequest.idempotency_key == idempotency_key))
        if existing:
            tx = db.get(Transaction, existing.transaction_id)
            return {"transaction_id": str(tx.id), "status": tx.status, "replayed": True}
        raise HTTPException(409, "Transfer conflict; retry with a new idempotency key")
