import os
import sqlite3
import tempfile
import time
from datetime import datetime, timedelta, timezone
from uuid import UUID
from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from sqlalchemy import select, func, update
from sqlalchemy.orm import Session
from starlette.background import BackgroundTask
from . import APP_VERSION
from .db import get_db, engine
from .deps import require_admin, require_owner
from .models import (User, Account, Transaction, AuditLog, InviteCode, RegistrationRequest, UserAvatar)
from .routes_user import iso
from .schemas import (AdminCreateUserIn, AdminUpdateUserIn, AdminPasswordIn, AdminBalanceIn, InviteCreateIn,
                      LegacyInviteIn, ApproveIn, SettingsIn)
from .security import hash_password
from .services import (audit, utcnow, create_user_with_account, grant_points, move_points, get_system_account,
                       get_system_user, get_setting, set_setting, registration_mode, username_taken,
                       new_invite_code, format_invite, user_account, RESERVED_USERNAMES)

router = APIRouter(prefix="/v1/admin")
STARTED = time.time()


def can_manage(actor: User, target: User) -> bool:
    """Владелец управляет всеми; администратор — только обычными пользователями."""
    if target.role == "system":
        return False
    if actor.role == "owner":
        return True
    return actor.role == "administrator" and target.role == "user"


def _get_target(db: Session, actor: User, user_id: UUID) -> User:
    target = db.get(User, user_id)
    if not target or target.role == "system":
        raise HTTPException(404, "User not found")
    if not can_manage(actor, target) and target.id != actor.id:
        raise HTTPException(403, "Permission denied for this user")
    return target


def _user_row(u: User, a: Account | None) -> dict:
    return {"id": str(u.id), "username": u.username, "display_name": u.display_name, "role": u.role,
            "is_active": u.is_active, "active": u.is_active, "created_at": iso(u.created_at),
            "last_login_at": iso(u.last_login_at), "avatar_version": u.avatar_version,
            "account_number": a.account_number if a else None, "balance_minor": a.balance_minor if a else 0}


# ------------------------------------------------------------ обзор
@router.get("/overview")
def overview(db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    day_ago = utcnow() - timedelta(days=1)
    week_ago = utcnow() - timedelta(days=7)
    real = User.role != "system"
    sysacc = get_system_account(db)
    circulating = db.scalar(select(func.coalesce(func.sum(Account.balance_minor), 0))
                            .join(User, User.id == Account.user_id).where(real)) or 0
    return {
        "server": {"version": APP_VERSION, "time": iso(utcnow()), "uptime_seconds": int(time.time() - STARTED),
                   "database": engine.dialect.name, "registration_mode": registration_mode(db)},
        "users": {
            "total": db.scalar(select(func.count()).select_from(User).where(real)) or 0,
            "active": db.scalar(select(func.count()).select_from(User).where(real, User.is_active == True)) or 0,  # noqa: E712
            "admins": db.scalar(select(func.count()).select_from(User).where(User.role.in_(("administrator", "owner")))) or 0,
            "new_7d": db.scalar(select(func.count()).select_from(User).where(real, User.created_at >= week_ago)) or 0,
            "with_avatar": db.scalar(select(func.count()).select_from(User).where(real, User.avatar_version > 0)) or 0,
        },
        "points": {"in_circulation_minor": int(circulating), "issued_minor": int(-sysacc.balance_minor) if sysacc else 0},
        "transactions": {
            "total": db.scalar(select(func.count()).select_from(Transaction)) or 0,
            "last_24h": db.scalar(select(func.count()).select_from(Transaction).where(Transaction.created_at >= day_ago)) or 0,
            "volume_24h_minor": int(db.scalar(select(func.coalesce(func.sum(Transaction.amount_minor), 0))
                                              .where(Transaction.created_at >= day_ago)) or 0),
        },
        "pending_requests": db.scalar(select(func.count()).select_from(RegistrationRequest)
                                      .where(RegistrationRequest.status == "pending")) or 0,
        "active_invites": db.scalar(select(func.count()).select_from(InviteCode).where(
            InviteCode.revoked == False, InviteCode.uses < InviteCode.max_uses, InviteCode.expires_at > utcnow())) or 0,  # noqa: E712
    }


# ------------------------------------------------------------ пользователи
@router.get("/users")
def admin_users(db: Session = Depends(get_db), _admin: User = Depends(require_admin),
                q: str = "", status: str = "all", limit: int = 200, offset: int = 0):
    query = (select(User, Account).join(Account, Account.user_id == User.id, isouter=True)
             .where(User.role != "system").order_by(User.created_at.desc()))
    term = q.strip().lower()
    if term:
        like = f"%{term}%"
        query = query.where(func.lower(User.username).like(like) | func.lower(User.display_name).like(like))
    if status == "active":
        query = query.where(User.is_active == True)  # noqa: E712
    elif status == "disabled":
        query = query.where(User.is_active == False)  # noqa: E712
    rows, seen = [], set()
    for u, a in db.execute(query.limit(min(max(limit, 1), 500)).offset(max(offset, 0))).all():
        if u.id in seen:
            continue
        seen.add(u.id)
        rows.append(_user_row(u, a))
    return rows


@router.post("/users")
def admin_create_user(data: AdminCreateUserIn, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    if data.role != "user" and admin.role != "owner":
        raise HTTPException(403, "Only the owner can create administrators")
    username = data.username.lower()
    if username in RESERVED_USERNAMES and admin.role != "owner":
        raise HTTPException(409, "Username is reserved")
    if username_taken(db, username):
        raise HTTPException(409, "Username is already taken")
    user, account = create_user_with_account(db, username, data.display_name, hash_password(data.password),
                                             role=data.role, initial_balance_minor=data.initial_balance_minor,
                                             grant_comment="Начальный баланс")
    audit(db, admin.id, "user_created", f"user_id={user.id} username={user.username} role={user.role}")
    db.commit()
    return {**_user_row(user, account)}


@router.get("/users/{user_id}")
def admin_user_detail(user_id: UUID, db: Session = Depends(get_db), _admin: User = Depends(require_admin)):
    u = db.get(User, user_id)
    if not u or u.role == "system":
        raise HTTPException(404, "User not found")
    acc = db.scalar(select(Account).where(Account.user_id == u.id))
    return _user_row(u, acc)


@router.patch("/users/{user_id}")
def admin_update_user(user_id: UUID, data: AdminUpdateUserIn, db: Session = Depends(get_db),
                      admin: User = Depends(require_admin)):
    target = _get_target(db, admin, user_id)
    changes = []
    if data.display_name is not None and data.display_name.strip() != target.display_name:
        changes.append(f"display_name:{target.display_name}->{data.display_name.strip()}")
        target.display_name = data.display_name.strip()
    if data.role is not None and data.role != target.role:
        if admin.role != "owner":
            raise HTTPException(403, "Only the owner can change roles")
        if target.id == admin.id:
            raise HTTPException(400, "You cannot change your own role")
        changes.append(f"role:{target.role}->{data.role}")
        target.role = data.role
        target.token_version += 1
    if data.is_active is not None and data.is_active != target.is_active:
        if target.id == admin.id and not data.is_active:
            raise HTTPException(400, "Cannot deactivate your own account")
        if target.id == admin.id or can_manage(admin, target):
            changes.append("activated" if data.is_active else "deactivated")
            target.is_active = data.is_active
        else:
            raise HTTPException(403, "Permission denied for this user")
    if changes:
        audit(db, admin.id, "user_updated", f"user_id={target.id} " + "; ".join(changes))
        db.commit()
    acc = db.scalar(select(Account).where(Account.user_id == target.id))
    return _user_row(target, acc)


@router.post("/users/{user_id}/status")  # совместимость со старым клиентом
def set_user_status(user_id: UUID, active: bool, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    row = admin_update_user(user_id, AdminUpdateUserIn(is_active=active), db, admin)
    return {"id": row["id"], "active": row["is_active"]}


@router.post("/users/{user_id}/password")
def admin_reset_password(user_id: UUID, data: AdminPasswordIn, db: Session = Depends(get_db),
                         admin: User = Depends(require_admin)):
    target = _get_target(db, admin, user_id)
    target.password_hash = hash_password(data.new_password)
    target.token_version += 1
    audit(db, admin.id, "password_reset", f"user_id={target.id}")
    db.commit()
    return {"ok": True}


@router.post("/users/{user_id}/balance")
def admin_adjust_balance(user_id: UUID, data: AdminBalanceIn, db: Session = Depends(get_db),
                         admin: User = Depends(require_admin)):
    if data.amount_minor == 0:
        raise HTTPException(422, "Amount must not be zero")
    target = _get_target(db, admin, user_id)
    acc = user_account(db, target.id)
    if not acc:
        raise HTTPException(400, "User has no active account")
    sysacc = get_system_account(db)
    if data.amount_minor > 0:
        move_points(db, sysacc, acc, data.amount_minor, f"Начисление: {data.reason}", sender_may_go_negative=True)
    else:
        move_points(db, acc, sysacc, -data.amount_minor, f"Списание: {data.reason}")
    audit(db, admin.id, "balance_adjusted", f"user_id={target.id} amount_minor={data.amount_minor} reason={data.reason}")
    db.commit()
    db.refresh(acc)
    return {"ok": True, "balance_minor": acc.balance_minor}


@router.delete("/users/{user_id}/avatar")
def admin_remove_avatar(user_id: UUID, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    target = _get_target(db, admin, user_id)
    row = db.get(UserAvatar, target.id)
    if row:
        db.delete(row)
    target.avatar_version = 0
    audit(db, admin.id, "avatar_removed", f"user_id={target.id}")
    db.commit()
    return {"ok": True}


# ------------------------------------------------------------ приглашения
def _invite_row(i: InviteCode, creators: dict) -> dict:
    now = utcnow()
    state = "revoked" if i.revoked else "used" if i.uses >= i.max_uses else "expired" if i.expires_at < now else "active"
    return {"id": str(i.id), "code": format_invite(i.code), "note": i.note, "max_uses": i.max_uses, "uses": i.uses,
            "initial_balance_minor": i.initial_balance_minor, "expires_at": iso(i.expires_at),
            "created_at": iso(i.created_at), "revoked": i.revoked, "state": state,
            "created_by": creators.get(i.created_by, "")}


@router.get("/invites")
def list_invites(db: Session = Depends(get_db), _admin: User = Depends(require_admin)):
    rows = db.scalars(select(InviteCode).order_by(InviteCode.created_at.desc()).limit(300)).all()
    creators = {u.id: u.display_name for u in db.scalars(select(User).where(User.id.in_({r.created_by for r in rows}))).all()} if rows else {}
    return [_invite_row(r, creators) for r in rows]


@router.post("/invites")
def create_invites(data: InviteCreateIn, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    created = []
    for _ in range(data.count):
        inv = InviteCode(code=new_invite_code(), created_by=admin.id, note=data.note.strip(),
                         max_uses=data.max_uses, initial_balance_minor=data.initial_balance_minor,
                         expires_at=utcnow() + timedelta(days=data.expires_in_days))
        db.add(inv)
        created.append(inv)
    db.flush()
    audit(db, admin.id, "invites_created", f"count={data.count} max_uses={data.max_uses} days={data.expires_in_days}")
    db.commit()
    return [_invite_row(i, {admin.id: admin.display_name}) for i in created]


@router.post("/invites/{invite_id}/revoke")
def revoke_invite(invite_id: UUID, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    inv = db.get(InviteCode, invite_id)
    if not inv:
        raise HTTPException(404, "Invite not found")
    inv.revoked = True
    audit(db, admin.id, "invite_revoked", f"invite_id={inv.id}")
    db.commit()
    return {"ok": True}


@router.post("/invitations")  # совместимость со старым клиентом
def legacy_invitation(data: LegacyInviteIn, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    row = create_invites(InviteCreateIn(expires_in_days=data.expires_in_days), db, admin)[0]
    return {"invitation_token": row["code"], "code": row["code"], "expires_at": row["expires_at"]}


# ------------------------------------------------------------ заявки на регистрацию
def _request_row(r: RegistrationRequest) -> dict:
    return {"id": str(r.id), "username": r.username, "display_name": r.display_name, "message": r.message,
            "status": r.status, "created_at": iso(r.created_at), "decided_at": iso(r.decided_at)}


@router.get("/requests")
def list_requests(status: str = "pending", db: Session = Depends(get_db), _admin: User = Depends(require_admin)):
    q = select(RegistrationRequest).order_by(RegistrationRequest.created_at.desc()).limit(200)
    if status in ("pending", "approved", "rejected"):
        q = q.where(RegistrationRequest.status == status)
    return [_request_row(r) for r in db.scalars(q).all()]


@router.post("/requests/{request_id}/approve")
def approve_request(request_id: UUID, data: ApproveIn | None = None, db: Session = Depends(get_db),
                    admin: User = Depends(require_admin)):
    r = db.get(RegistrationRequest, request_id)
    if not r or r.status != "pending":
        raise HTTPException(404, "Pending request not found")
    if db.scalar(select(User.id).where(func.lower(User.username) == r.username.lower())):
        raise HTTPException(409, "Username is already taken")
    bonus = data.initial_balance_minor if data and data.initial_balance_minor is not None \
        else int(get_setting(db, "registration_bonus_minor") or 0)
    user, _ = create_user_with_account(db, r.username, r.display_name, r.password_hash, initial_balance_minor=bonus)
    r.status, r.decided_by, r.decided_at = "approved", admin.id, utcnow()
    audit(db, admin.id, "registration_approved", f"user_id={user.id} username={user.username}")
    db.commit()
    return {"ok": True, "user_id": str(user.id)}


@router.post("/requests/{request_id}/reject")
def reject_request(request_id: UUID, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    r = db.get(RegistrationRequest, request_id)
    if not r or r.status != "pending":
        raise HTTPException(404, "Pending request not found")
    r.status, r.decided_by, r.decided_at = "rejected", admin.id, utcnow()
    audit(db, admin.id, "registration_rejected", f"username={r.username}")
    db.commit()
    return {"ok": True}


# ------------------------------------------------------------ транзакции, журнал
@router.get("/transactions")
def admin_transactions(db: Session = Depends(get_db), _admin: User = Depends(require_admin),
                       user_id: UUID | None = None, limit: int = 100, offset: int = 0):
    q = select(Transaction).order_by(Transaction.created_at.desc()).limit(min(max(limit, 1), 500)).offset(max(offset, 0))
    if user_id:
        mine = select(Account.id).where(Account.user_id == user_id)
        q = q.where(Transaction.sender_account_id.in_(mine) | Transaction.recipient_account_id.in_(mine))
    rows = db.scalars(q).all()
    acc_ids = {t.sender_account_id for t in rows} | {t.recipient_account_id for t in rows}
    accs = {a.id: a for a in db.scalars(select(Account).where(Account.id.in_(acc_ids))).all()} if acc_ids else {}
    users = {u.id: u for u in db.scalars(select(User).where(User.id.in_({a.user_id for a in accs.values()}))).all()} if accs else {}

    def who(acc_id):
        a = accs.get(acc_id)
        u = users.get(a.user_id) if a else None
        if not u:
            return {"id": None, "name": "?", "username": "?"}
        if u.role == "system":
            return {"id": None, "name": "FBANK (система)", "username": "system"}
        return {"id": str(u.id), "name": u.display_name, "username": u.username}
    return [{"id": str(t.id), "sender": who(t.sender_account_id), "recipient": who(t.recipient_account_id),
             "amount_minor": t.amount_minor, "comment": t.comment, "status": t.status,
             "created_at": iso(t.created_at)} for t in rows]


@router.get("/audit")
def admin_audit(db: Session = Depends(get_db), _admin: User = Depends(require_admin), limit: int = 200, offset: int = 0):
    rows = db.scalars(select(AuditLog).order_by(AuditLog.created_at.desc())
                      .limit(min(max(limit, 1), 500)).offset(max(offset, 0))).all()
    actors = {u.id: u for u in db.scalars(select(User).where(User.id.in_({r.actor_id for r in rows}))).all()} if rows else {}
    return [{"id": str(x.id), "actor_id": str(x.actor_id),
             "actor": ("FBANK" if actors.get(x.actor_id) and actors[x.actor_id].role == "system"
                       else actors[x.actor_id].username if x.actor_id in actors else "?"),
             "action": x.action, "details": x.details, "created_at": iso(x.created_at)} for x in rows]


# ------------------------------------------------------------ настройки и резервная копия
@router.get("/settings")
def get_settings(db: Session = Depends(get_db), _admin: User = Depends(require_admin)):
    return {"registration_mode": registration_mode(db),
            "registration_bonus_minor": int(get_setting(db, "registration_bonus_minor") or 0)}


@router.put("/settings")
def put_settings(data: SettingsIn, db: Session = Depends(get_db), admin: User = Depends(require_admin)):
    if data.registration_mode is not None:
        set_setting(db, "registration_mode", data.registration_mode)
    if data.registration_bonus_minor is not None:
        set_setting(db, "registration_bonus_minor", str(data.registration_bonus_minor))
    audit(db, admin.id, "settings_changed", data.model_dump_json(exclude_none=True))
    db.commit()
    return get_settings(db, admin)


@router.get("/backup")
def backup(db: Session = Depends(get_db), owner: User = Depends(require_owner)):
    """Скачать копию базы (только SQLite). Для PostgreSQL используйте pg_dump."""
    if engine.dialect.name != "sqlite":
        raise HTTPException(400, "Backup download works for SQLite only. Use pg_dump for PostgreSQL.")
    src_path = engine.url.database
    fd, tmp_path = tempfile.mkstemp(suffix=".db")
    os.close(fd)
    src, dst = sqlite3.connect(src_path), sqlite3.connect(tmp_path)
    try:
        src.backup(dst)
    finally:
        dst.close()
        src.close()
    audit(db, owner.id, "backup_downloaded", "")
    db.commit()
    name = "fbank-backup-" + datetime.now().strftime("%Y%m%d-%H%M") + ".db"
    return FileResponse(tmp_path, filename=name, media_type="application/octet-stream",
                        background=BackgroundTask(os.remove, tmp_path))
