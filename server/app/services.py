"""Общая логика: настройки, счета, переводы, журнал действий."""
import secrets
import uuid
from datetime import datetime, timezone
from fastapi import HTTPException
from sqlalchemy import select, update
from sqlalchemy.orm import Session
from .models import (User, Account, Transaction, LedgerEntry, AuditLog, AppSetting, TransferRequest)

SYSTEM_USERNAME = "fbank-system"
DEFAULT_SETTINGS = {"registration_mode": "invite", "registration_bonus_minor": "0"}
RESERVED_USERNAMES = {"system", "fbank", "fbank-system", "admin", "administrator", "root", "support", "owner"}
INVITE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # без похожих O/0 и I/1


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


# ---------- настройки ----------
def get_setting(db: Session, key: str) -> str:
    row = db.get(AppSetting, key)
    return row.value if row else DEFAULT_SETTINGS.get(key, "")


def set_setting(db: Session, key: str, value: str) -> None:
    row = db.get(AppSetting, key)
    if row:
        row.value = value
    else:
        db.add(AppSetting(key=key, value=value))


def registration_mode(db: Session) -> str:
    mode = get_setting(db, "registration_mode")
    return mode if mode in ("invite", "approval", "closed") else "invite"


# ---------- журнал ----------
def audit(db: Session, actor_id, action: str, details: str = "") -> None:
    db.add(AuditLog(actor_id=actor_id, action=action, details=details[:2000]))


# ---------- счета ----------
def new_account_number() -> str:
    return "FB-" + secrets.token_hex(6).upper()


def get_system_user(db: Session) -> User:
    user = db.scalar(select(User).where(User.role == "system"))
    if not user:
        raise RuntimeError("System user missing; startup bootstrap did not run")
    return user


def get_system_account(db: Session) -> Account:
    sysuser = get_system_user(db)
    return db.scalar(select(Account).where(Account.user_id == sysuser.id))


def user_account(db: Session, user_id) -> Account | None:
    return db.scalar(select(Account).where(Account.user_id == user_id, Account.status == "active"))


def move_points(db: Session, sender: Account, recipient: Account, amount: int, comment: str,
                sender_may_go_negative: bool = False) -> Transaction:
    """Атомарно переводит баллы и пишет проводки. Коммит делает вызывающий код.

    Баланс проверяется прямо в UPDATE (balance >= amount), поэтому два одновременных
    перевода не смогут увести счёт в минус — ни в SQLite, ни в PostgreSQL.
    """
    if amount <= 0:
        raise HTTPException(422, "Amount must be positive")
    # Берём блокировки в одном порядке (по id), чтобы встречные переводы не зависали (PostgreSQL)
    ids = sorted([sender.id, recipient.id], key=lambda x: str(x))
    db.execute(select(Account.id).where(Account.id.in_(ids)).order_by(Account.id).with_for_update())
    debit = update(Account).where(Account.id == sender.id)
    if not sender_may_go_negative:
        debit = debit.where(Account.balance_minor >= amount)
    result = db.execute(debit.values(balance_minor=Account.balance_minor - amount).execution_options(synchronize_session=False))
    if result.rowcount != 1:
        raise HTTPException(409, "Insufficient balance")
    db.execute(update(Account).where(Account.id == recipient.id)
               .values(balance_minor=Account.balance_minor + amount).execution_options(synchronize_session=False))
    tx = Transaction(sender_account_id=sender.id, recipient_account_id=recipient.id,
                     amount_minor=amount, currency="FB", comment=comment[:240])
    db.add(tx)
    db.flush()
    db.add_all([
        LedgerEntry(transaction_id=tx.id, account_id=sender.id, amount_minor=-amount),
        LedgerEntry(transaction_id=tx.id, account_id=recipient.id, amount_minor=amount),
    ])
    db.flush()
    db.refresh(sender)
    db.refresh(recipient)
    return tx


def grant_points(db: Session, account: Account, amount: int, comment: str) -> Transaction | None:
    """Начисление «из воздуха»: переводится со служебного счёта FBANK (он может уходить в минус)."""
    if amount <= 0:
        return None
    return move_points(db, get_system_account(db), account, amount, comment, sender_may_go_negative=True)


def create_user_with_account(db: Session, username: str, display_name: str, password_hash: str,
                             role: str = "user", initial_balance_minor: int = 0,
                             grant_comment: str = "Welcome bonus") -> tuple[User, Account]:
    user = User(username=username.lower(), display_name=display_name.strip(), password_hash=password_hash, role=role)
    db.add(user)
    db.flush()
    account = Account(user_id=user.id, account_number=new_account_number(), currency="FB", balance_minor=0)
    db.add(account)
    db.flush()
    if initial_balance_minor > 0:
        grant_points(db, account, initial_balance_minor, grant_comment)
    return user, account


def username_taken(db: Session, username: str) -> bool:
    from sqlalchemy import func
    from .models import RegistrationRequest
    name = username.lower()
    if db.scalar(select(User.id).where(func.lower(User.username) == name)):
        return True
    return bool(db.scalar(select(RegistrationRequest.id).where(
        func.lower(RegistrationRequest.username) == name, RegistrationRequest.status == "pending")))


# ---------- приглашения ----------
def new_invite_code() -> str:
    return "VINC" + "".join(secrets.choice(INVITE_ALPHABET) for _ in range(12))


def format_invite(code: str) -> str:
    return "-".join([code[:4], code[4:8], code[8:12], code[12:16]]) if len(code) == 16 else code


def normalize_invite(raw: str) -> str:
    code = "".join(ch for ch in raw.upper() if ch.isalnum())
    if len(code) == 12:  # человек не ввёл префикс VINC
        code = "VINC" + code
    return code
